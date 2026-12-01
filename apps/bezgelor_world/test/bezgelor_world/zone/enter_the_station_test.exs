defmodule BezgelorWorld.Zone.EnterTheStationTest do
  @moduledoc """
  Production report 17 (bez-6d35): in "Enter the Station" (5868, Levian Bay world 1387), stepping
  onto the surface teleporter completed "Use the Teleporter to follow ... into Star-Comm Station"
  (9206) and moved nobody. The step now moves the player to the Elder Vault's hub pad
  (`BezgelorWorld.ObjectiveTeleports`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Zone.Instance

  # The objective's marker (WorldLocation2 19318) on the surface pad, and a spot beside it.
  @marker {-2682.5, -1027.1, -5874.5}
  @beside {-2672.0, -1027.1, -5874.5}
  @arrival {-2712.117, -1322.585, -5896.122}

  setup do
    id = 70_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)
    # At the teleporter step: the Star-Comm power is on (9205 done).
    MemoryStore.save_quest(id, %{id: 5868, state: 1, flags: 2, objectives: [1, 0, 0], reset: nil})
    zone = start_zone(world_id: 1387, instance_id: 800_000 + System.unique_integer([:positive]))
    {:ok, id: id, zone: zone}
  end

  test "stepping onto the surface teleporter moves the player into the Elder Vault", %{
    id: id,
    zone: zone
  } do
    guid =
      enter(zone, connection(), id: id, position: @beside, character: [level: 3], health: 10_000)

    collect_packets(200)

    Instance.player_moved(zone, guid, {-2677.0, -1027.1, -5874.5}, nil)
    _ = Instance.info(zone)
    Instance.player_moved(zone, guid, @marker, nil)

    assert_receive {:teleport_to, location}, 3_000
    assert location.world_id == 1387
    assert location.position == @arrival
    assert location.world_zone == 2599

    # The step itself was credited.
    assert get_in(MemoryStore.dump(id), [:quests, 5868, :objectives]) |> Enum.at(1) == 1
  end
end
