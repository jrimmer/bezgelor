defmodule BezgelorWorld.Spell.FieldDamageTicksTest do
  @moduledoc """
  The damage of an Aura cast method field ticks for the field's duration, in a real zone instance.

  Telekinetic Storm (Esper), Pyrokinetic Flame (Esper) and Unsteady Miasma (Engineer) proxy a
  spell of the Aura cast method (Spell4Base castMethod 10) with a duration (Spell4.spellDuration:
  7, 6 and 3 s) whose Damage row has a tickTime (1 s), no durationTime and flag 0x2 (until
  removed). Like the other until-removed rows of such a spell (`Spell.AuraEffects.bounded/2`), the
  row lasts the spell's duration: a damage-over-time aura on each unit the field hits, one hit a
  second. It used to hit once and stop (player reports: "ticks once").
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorWorld.Zone.Instance

  @pos {1000.0, 10.0, 1000.0}

  # Tier 1 Spell4 of each ability: the player's cast, and the field spells it leads to
  # (Telekinetic Storm's by the Psi Points spent: 0 to 4).
  @telekinetic_storm {32_814, [32_828, 32_831, 32_832, 32_833, 32_834]}
  @pyrokinetic_flame {36_821, [43_973]}
  @unsteady_miasma {41_484, [41_491]}

  setup do
    {zone, world_id} = start_zone()
    {:ok, zone: zone, world_id: world_id}
  end

  # Cast `spell4` and wait for the creature's health to fall `n` times; returns the healths seen.
  defp health_drops(ctx, id, class, {spell4, fields}, ground?, n) do
    player = enter_player(ctx.zone, id, position: @pos, health: 100_000, class: class, level: 10)
    point = ahead(@pos, 0.0, 4.0)
    mob = spawn_creature(ctx.world_id, point, health: 100_000, level: 10)
    # Psi Points, Volatility and the rest: enough of every resource to cast.
    for vital <- 0..20, do: Instance.change_vital(ctx.zone, player, vital, 1000)

    request = %{spell4_id: spell4, target_id: mob, client_cast_id: 1}
    request = if ground?, do: Map.put(request, :ground_position, point), else: request
    Instance.cast_spell(ctx.zone, player, request)

    healths =
      sample_health(ctx.zone, mob, n, System.monotonic_time(:millisecond) + n * 1_000 + 3_000, [
        100_000
      ])

    assert length(healths) > n,
           "the field's damage did not tick #{n} times: health #{inspect(healths)}"

    auras = Map.values(Map.get(creature(ctx.zone, mob), :auras, %{}))

    assert Enum.any?(auras, &(&1.spell4_id in fields and is_map(Map.get(&1, :periodic)))),
           "no damage-over-time aura of the field spell on the creature: #{inspect(Enum.map(auras, & &1.spell4_id))}"

    assert_consistent(ctx.zone)
    healths
  end

  # The creature's health each time it changes (oldest first), until it changed `n` times or
  # the deadline passed.
  defp sample_health(zone, mob, n, deadline, seen) do
    seen = Enum.dedup(seen ++ [creature(zone, mob).entity.health])

    if length(seen) > n or System.monotonic_time(:millisecond) > deadline do
      seen
    else
      Process.sleep(50)
      sample_health(zone, mob, n, deadline, seen)
    end
  end

  test "Telekinetic Storm damages every second, not once", ctx do
    healths = health_drops(ctx, 1, 3, @telekinetic_storm, false, 3)
    assert healths == Enum.sort(healths, :desc)
  end

  test "Pyrokinetic Flame damages every second, not once", ctx do
    healths = health_drops(ctx, 2, 3, @pyrokinetic_flame, true, 3)
    assert healths == Enum.sort(healths, :desc)
  end

  test "Unsteady Miasma damages every second, not once", ctx do
    healths = health_drops(ctx, 3, 2, @unsteady_miasma, true, 2)
    assert healths == Enum.sort(healths, :desc)
  end
end
