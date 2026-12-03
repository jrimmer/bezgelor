defmodule BezgelorWorld.Spell.CombatEntryCastZoneTest do
  @moduledoc """
  A press made as combat begins (bez-vzd, report 31).

  The report's dead presses were not caused by the sprint stopping on entering
  combat: in all six cases in the dev log (20:51:54 to 20:54:58) the press came
  while the player's ClientEntityCommand stream showed it still running, and
  Discharge's pulse spell 58832 was taken as interrupted by movement (its
  propertyFlags 0x4000042 have 0x40), so the next movement packet cancelled it
  (`Caster.moved/3`). The press after the player stopped always pulsed. These tests
  pin both halves: entering combat (and losing the free sprint) during a cast leaves
  the cast alone, and a cast that movement cancels says so in the debug log. Since
  then movement in the first second of such a cast doesn't cancel it, and since #462
  Discharge is Mobile: Stationary is 0x200, which it lacks
  (`BezgelorWorld.Spell.StationaryCastZoneTest`).
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase
  import ExUnit.CaptureLog

  alias BezgelorWorld.Zone.Instance

  require Logger

  @pos {1000.0, 10.0, 1000.0}
  @discharge 38_201
  # Meditate's channel: Stationary (propertyFlags 0x10000200), a pulse every 1000 ms to 5000.
  @meditate 32_818
  @power_charge 42_569
  # Sprint - Tier 2: Sprint mode's free sprint out of combat (Zone.Mobility).
  @free_sprint 80_529

  @moduletag timeout: 120_000

  setup do
    {zone, world_id} = start_zone(975_000)
    previous = Logger.level()
    on_exit(fn -> Logger.configure(level: previous) end)
    {:ok, zone: zone, world_id: world_id}
  end

  defp auras(zone, guid),
    do: zone |> Instance.spell_state(guid) |> Map.get(:auras, []) |> Enum.map(& &1.spell4_id)

  defp in_combat?(zone, guid), do: MapSet.member?(zone_state(zone).players_in_combat, guid)

  test "a sprinting player presses Discharge as it enters combat: the cast pulses and the sprint stops",
       ctx do
    guid = enter_player(ctx.zone, 1, class: 4, position: @pos, health: 100_000)
    creature = spawn_creature(ctx.world_id, ahead(@pos, 0.0, 6.0), health: 1_000_000)

    # Sprint mode out of combat: the free sprint is on.
    Instance.mobility(ctx.zone, guid, {:move_speed, 2})
    eventually(fn -> @free_sprint in auras(ctx.zone, guid) end, 3_000, "no free sprint")
    refute in_combat?(ctx.zone, guid)

    # The press and the creature's attack together: the player enters combat on the
    # zone's next tick, before the channel's first pulse (410 ms).
    cast(ctx.zone, guid, @discharge, guid, 1)
    Instance.creature_enter_combat(ctx.zone, creature, guid)

    eventually(fn -> in_combat?(ctx.zone, guid) end, 2_000, "never entered combat")

    eventually(
      fn -> @free_sprint not in auras(ctx.zone, guid) end,
      2_000,
      "the sprint didn't stop"
    )

    # Power Charge is proxied by a pulse only in combat: the cast pulsed.
    eventually(fn -> @power_charge in auras(ctx.zone, guid) end, 2_000, "Discharge never pulsed")
  end

  # A move right after the press no longer cancels the cast: the first 1000 ms are a grace
  # (the owner's call, `BezgelorWorld.Spell.StationaryCastZoneTest`). A 3 m move after the
  # grace, between Meditate's first pulse (1000 ms) and its second (2000 ms), still does.
  test "moving 3 m during Meditate after the grace cancels it, and the debug log says why", ctx do
    guid = enter_player(ctx.zone, 2, class: 3, position: @pos, health: 100_000)
    Logger.configure(level: :debug)

    log =
      capture_log([level: :debug], fn ->
        cast(ctx.zone, guid, {:spell4, @meditate}, guid, 1)

        {_id, cast} =
          Enum.find(zone_state(ctx.zone).player_info[guid].caster.pending, &(elem(&1, 1).spell4.id == @meditate))

        Process.sleep(max(cast.started_at + 1_020 - System.monotonic_time(:millisecond), 0))
        {x, y, z} = @pos
        move(ctx.zone, guid, {x + 3.0, y, z})
        _ = zone_state(ctx.zone)
      end)

    Logger.configure(level: :warning)

    assert log =~
             ~r/\[Cast\] #{guid} cast \d+ \(spell4 32818\) ended after 1 of 5 execution\(s\): the caster moved/

    assert log =~ "interrupted by movement (propertyFlags 0x200)"
  end
end
