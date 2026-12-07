defmodule BezgelorWorld.Spell.AugmentedBladeToggleTest do
  @moduledoc """
  Augmented Blade (player reports, 2026-12-02): proc trigger 87 (the holder's vital changed) and a
  proc's own condition (dataBits06) turn it off under 250 Kinetic Energy, and the press that turns
  a toggle off skips the cost of turning it on.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.{Caster, PlayerProperties, Procs}

  @pos {100.0, 0.0, 100.0}
  @yaw 1.5
  @warrior 1

  defp player(level, extra) do
    Map.merge(
      %{
        guid: 0x2000_0001,
        type: :player,
        entity_type: 20,
        class: @warrior,
        race: 1,
        sex: 0,
        position: @pos,
        rotation: {@yaw, 0.0, 0.0},
        hit_radius: 1.0,
        faction: 166,
        level: level,
        health: 1_000,
        max_health: 5_000,
        shield: 0,
        max_shield: 0,
        properties: PlayerProperties.base(@warrior, level) |> Map.put(35, 300.0),
        alive?: true,
        vitals: %{},
        auras: [],
        abilities: [],
        action_set: []
      },
      extra
    )
  end

  defp world(units) do
    counter = :counters.new(1, [])

    %{
      units_near: fn _position, _radius -> units end,
      unit: fn guid -> Enum.find(units, &(&1.guid == guid)) end,
      random: fn
        95, 103 -> 100
        1, 10_000 -> 9_999
        low, _high -> low
      end,
      effect_id: fn ->
        :counters.add(counter, 1, 1)
        :counters.get(counter, 1)
      end
    }
  end

  defp flat(actions),
    do:
      Enum.flat_map(actions, fn
        {:impact, _, _, landed, _} -> landed
        a -> [a]
      end)

  describe "proc trigger 87 (vital changed) and a proc's condition" do
    # Augmented Blade's KE drain (79753) holds this proc: cast 57357 "Spell Remove" when the
    # Kinetic Energy is under 250 (condition 37374).
    @turn_off %{
      effect_unique_id: 1,
      spell4_id: 79753,
      caster_guid: 0x2000_0001,
      proc: %{
        trigger: 87,
        spell4_id: 57357,
        chance: 1.0,
        target: 9,
        cooldown_ms: 250,
        charges: 0,
        condition: 37374,
        ready_at: nil
      }
    }

    test "Augmented Blade turns off under 250 Kinetic Energy, not above" do
      auras = %{1 => @turn_off}
      always = fn -> 0.0 end

      {_, _, casts} =
        Procs.fire(auras, :vital_changed, 0x2000_0001, nil, 0,
          unit: player(24, %{vitals: %{6 => 100}}),
          random: always
        )

      assert [{0x2000_0001, %{spell4_id: 57357}}] = casts

      {_, _, casts} =
        Procs.fire(auras, :vital_changed, 0x2000_0001, nil, 0,
          unit: player(24, %{vitals: %{6 => 600}}),
          random: always
        )

      assert casts == []
    end

    test "a vital-changed proc isn't used up" do
      {auras, _, _} =
        Procs.fire(%{1 => @turn_off}, :vital_changed, 0x2000_0001, nil, 0,
          unit: player(24, %{vitals: %{6 => 100}}),
          random: fn -> 0.0 end
        )

      assert Map.has_key?(auras, 1)
    end
  end

  describe "a toggle's turn-off press" do
    # Augmented Blade (base 30896, rank 1 Spell4 46935) costs 250 Kinetic Energy to turn on.
    test "goes through at low Kinetic Energy while the blade is on; turning it on still needs 250" do
      low_on = player(24, %{vitals: %{6 => 100}, auras: [46935]})
      {_c, actions} = Caster.cast(Caster.new(), %{spell4_base_id: 30896}, low_on, 0)
      refute Enum.any?(actions, &match?({_, :server_spell_cast_result, _}, &1))
      assert Enum.any?(actions, &match?({:schedule, _, _}, &1))

      low_off = player(24, %{vitals: %{6 => 100}})
      {_c, actions} = Caster.cast(Caster.new(), %{spell4_base_id: 30896}, low_off, 0)
      assert Enum.any?(actions, &match?({_, :server_spell_cast_result, _}, &1))
    end

    test "removes the blade and its Kinetic Energy drain, and puts nothing back" do
      # On: the blade's lifesteal (46935) and the drain (79753), Kinetic Energy to spare.
      on = player(24, %{vitals: %{6 => 600}, auras: [46935, 79753]})

      actions =
        run_all(Caster.new(), Caster.cast(Caster.new(), %{spell4_base_id: 30896}, on, 0), on)

      removed = for {:remove_auras, _guid, what, :removed, _} <- actions, do: what
      assert {:spell4_base, 30896} in removed
      assert {:spell4, 79753} in removed
      refute Enum.any?(actions, &match?({:apply_aura, _, %{spell4_id: 79753}}, &1))
    end

  end

  # Every cast the actions schedule, run in turn (proxies included), with all their actions.
  defp run_all(_c, {c, actions}, unit), do: run_all(c, actions, unit, 0, actions)

  defp run_all(c, actions, unit, depth, acc) when depth < 6 do
    Enum.reduce(for({:schedule, at, id} <- actions, do: {at, id}), {c, acc}, fn {at, id},
                                                                                {c, acc} ->
      {c, more} = Caster.execute(c, id, unit, at, world([unit]))
      more = flat(more)
      {c, acc} = {c, acc ++ more}
      {c, run_all(c, more, unit, depth + 1, acc)}
    end)
    |> elem(1)
  end

  defp run_all(_c, _actions, _unit, _depth, acc), do: acc
end
