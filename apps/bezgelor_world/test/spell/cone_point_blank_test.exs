defmodule BezgelorWorld.Spell.ConePointBlankTest do
  @moduledoc """
  A melee cone starts a distance in front of its caster (TelegraphDamage param00: Stalker Shred
  38767's cone starts 1.0 m out, row 193). NexusForever takes the caster's own hit radius off
  that start (Telegraph.cs `casterHitRadius`), so a unit standing against the caster's body is
  inside the cone. Here the caster's radius was never passed, so a target whose body reached
  into the caster (centre under 0.5 m, a 1.0 m hit radius) was never hit: a stalker's Shred
  did no damage to a creature beside it (bot fights "futile" at distance 0, 2026-10-26).
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.Caster

  # Stalker - Shred - Damage 1 - Tier 1 (spell4 38767): a Multiphase cone, 6.5 m, 90 degrees.
  @shred_base 23_150

  defp player(yaw) do
    %{
      guid: 0x1000_0001,
      type: :player,
      position: {0.0, 0.0, 0.0},
      rotation: {yaw, 0.0, 0.0},
      alive?: true,
      hit_radius: 1.0,
      faction: 166,
      level: 2,
      unseen: MapSet.new(),
      health: 800,
      max_health: 800
    }
  end

  defp creature(x) do
    %{
      guid: 0x4000_0001,
      type: :creature,
      entity_type: 0,
      position: {x, 0.0, 0.0},
      rotation: {0.0, 0.0, 0.0},
      alive?: true,
      evading?: false,
      hit_radius: 1.0,
      faction: 171,
      level: 2,
      unseen: MapSet.new(),
      health: 1000,
      max_health: 1000
    }
  end

  # One Shred press from a player at the origin, facing the creature at (x, 0, 0), run to its end:
  # the damage the creature takes.
  defp shred_damage(x) do
    player = player(BezgelorCore.Telegraph.angle_to({0.0, 0.0, 0.0}, {x, 0.0, 0.0}))
    target = creature(x)

    world = %{
      world_id: nil,
      unit: fn id -> if id == target.guid, do: target, else: nil end,
      units_near: fn _position, _radius -> [target] end
    }

    request = %{
      spell4_base_id: @shred_base,
      tier: 1,
      target_id: target.guid,
      client_cast_id: 1,
      confirm_cast: true
    }

    {caster, actions} = Caster.cast(Caster.new(), request, player, 0)
    {_caster, executed} = run(caster, actions, player, world, 0)
    Enum.sum(for {:damage, guid, amount, _} <- executed, guid == target.guid, do: amount)
  end

  # Execute each scheduled execution of the cast, in order, at its time.
  defp run(caster, actions, player, world, now) do
    Enum.reduce(actions, {caster, []}, fn
      {:schedule, delay, cast_id}, {c, acc} ->
        {c, executed} = Caster.execute(c, cast_id, player, now + delay, world)
        {c, more} = run(c, executed, player, world, now + delay)
        {c, acc ++ executed ++ more}

      other, {c, acc} ->
        {c, acc ++ [other]}
    end)
  end

  test "Shred hits a creature standing against the caster, as it hits one a metre away" do
    assert shred_damage(0.0) > 0, "a creature at the caster's own position is inside the cone"

    assert shred_damage(0.3) > 0,
           "a creature whose body reaches into the caster is inside the cone"

    assert shred_damage(1.0) > 0, "a creature a metre in front is hit (the control)"
  end
end
