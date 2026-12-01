defmodule BezgelorWorld.Zone.ExitUnitsTest do
  @moduledoc """
  Production reports 7, 9 (bez-in1x) and 16 (bez-pcj2): the Ship Controls of "Last Resistance"
  (5594, Crimson Isle) and the Portal to Celestion of "The Path to Celestion" (6844, Everstar Grove)
  have activate spells that are Activate only; using them now moves the player
  (`BezgelorWorld.ObjectiveTeleports`).
  """
  use BezgelorWorld.ScriptCase, async: false

  import ExUnit.CaptureLog

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Zone.Instance

  setup do
    id = 70_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)
    {:ok, id: id}
  end

  # ClientActivateUnitCast; the activate spell is a ClientSideInteraction (the yes/no prompt),
  # answered yes as the client's window would.
  defp press(zone, guid, unit) do
    Instance.activate_unit(zone, guid, unit, :cast, 1)

    receive do
      {:sent, :server_spell_start, <<cast_id::little-32, _::binary>>, _} ->
        Instance.client_side_interaction(zone, guid, cast_id, 3)
        Instance.client_side_interaction(zone, guid, cast_id, 1)
    after
      2_000 -> flunk("no spell start")
    end
  end

  defp unit(zone, creature_id, near) do
    assert [creature | _] = creatures_of(zone, creature_id, near, 30.0)
    creature.entity.guid
  end

  test "the Ship Controls on the dock launch the ship: the step is credited and the player goes to Deradune",
       %{id: id} do
    # At the last step: the station sabotaged (8249) and 8365 done.
    MemoryStore.save_quest(id, %{id: 5594, state: 1, flags: 2, objectives: [1, 1, 0], reset: nil})
    zone = start_zone(world_id: 870, instance_id: 800_000 + System.unique_integer([:positive]))
    # Where the player of report 7 stood on the dock.
    at = {-8021.9, -926.6, -1277.7}
    guid = enter(zone, connection(), id: id, position: at, character: [level: 5], health: 10_000)
    collect_packets(200)

    press(zone, guid, unit(zone, 39962, at))

    assert_receive {:teleport_to, location}, 6_000
    assert location.world_id == 22
    assert location.world_zone == 484
    assert get_in(MemoryStore.dump(id), [:quests, 5594, :objectives]) |> Enum.at(2) == 1
  end

  test "the Portal to Celestion takes a player on The Path to Celestion into Celestion", %{id: id} do
    MemoryStore.save_quest(id, %{id: 6844, state: 1, flags: 2, objectives: [0], reset: nil})
    zone = start_zone(world_id: 990, instance_id: 800_000 + System.unique_integer([:positive]))
    # Beside the portal (its activation reaches 5 m).
    at = {652.0, -957.6, -3287.0}
    guid = enter(zone, connection(), id: id, position: at, character: [level: 4], health: 10_000)
    collect_packets(200)

    press(zone, guid, unit(zone, 32269, at))

    assert_receive {:teleport_to, location}, 6_000
    assert location.world_id == 51
    # Greenbough Glen, where the owner stood on vm1 (the quest's receiver, Glenview's Bulwark in
    # zone 1569, was 158 m away in another zone).
    assert location.world_zone == 1558
    assert location.position == {883.349, -908.834, -3116.26}
  end

  test "using a unit is logged with the unit and its creature (nothing else says a click arrived)",
       %{id: id} do
    MemoryStore.save_quest(id, %{id: 6844, state: 1, flags: 2, objectives: [0], reset: nil})
    zone = start_zone(world_id: 990, instance_id: 800_000 + System.unique_integer([:positive]))
    at = {652.0, -957.6, -3287.0}
    guid = enter(zone, connection(), id: id, position: at, character: [level: 4], health: 10_000)
    collect_packets(200)
    portal = unit(zone, 32269, at)

    previous = Logger.level()
    Logger.configure(level: :info)
    on_exit(fn -> Logger.configure(level: previous) end)

    log =
      capture_log(fn ->
        press(zone, guid, portal)
        # The activation completes with the cast: the move is what says it did.
        assert_receive {:teleport_to, _}, 6_000
      end)

    assert log =~ "[Activate] player #{guid} used unit #{portal} (creature 32269)"
  end
end
