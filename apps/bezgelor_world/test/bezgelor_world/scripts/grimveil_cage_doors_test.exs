defmodule BezgelorWorld.Scripts.GrimveilCageDoorsTest do
  @moduledoc """
  Player reports on "Information Extraction" (6660, Celestion): the gate to the Moodie cage pen does
  not open after accepting the quest. The pen's two Cage Doors (Creature2 31974, entity type 4, bound
  to the props 1337397 and 1337398) were never spawned, so the client kept its own closed props. They
  are now spawned from the captured data, shut, and each opens when its own activation (spell 116)
  succeeds (`BezgelorWorld.Scripts.GrimveilCageDoors`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.Packets.World.ServerEntityCreate
  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Scripts.GrimveilCageDoors

  @door 31_974
  @west_at {1676.317, -911.3986, -1871.813}
  @east_at {1710.652, -911.4516, -1882.403}
  @west_beside {1677.5, -911.4, -1871.8}
  @east_beside {1709.5, -911.4, -1882.4}

  setup do
    id = 71_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    zone =
      start_zone(
        world_id: 51,
        instance_id: 801_000 + System.unique_integer([:positive]),
        scripts: [{:creature, [@door], GrimveilCageDoors, nil}]
      )

    {:ok, id: id, zone: zone}
  end

  defp open?(zone, door), do: Instance.get_creature(zone, door)[:door_open] == true

  defp door(zone, at) do
    assert [%{entity: %{guid: guid}} = unit] = creatures_of(zone, @door, at, 1.0)
    {guid, unit}
  end

  test "the two cage doors stand shut, as doors on their props", %{zone: zone} do
    for {at, prop} <- [{@west_at, 1_337_397}, {@east_at, 1_337_398}] do
      {guid, unit} = door(zone, at)
      refute open?(zone, guid)
      create = ServerEntityCreate.from_creature(unit)
      assert create.entity_type == ServerEntityCreate.door_type()
      assert create.active_prop_id == prop
    end
  end

  test "using a door opens it, and its timer closes it again", %{id: id, zone: zone} do
    guid = enter(zone, connection(), id: id, position: @west_beside, health: 10_000)
    collect_packets(200)

    {west, _} = door(zone, @west_at)
    {east, _} = door(zone, @east_at)

    Instance.activate_unit(zone, guid, west)
    assert eventually(fn -> open?(zone, west) end, 5_000)
    refute open?(zone, east)

    Instance.player_moved(zone, guid, @east_beside, nil)
    Instance.activate_unit(zone, guid, east)
    assert eventually(fn -> open?(zone, east) end, 5_000)

    # A timer made for an earlier use finds a newer one and does nothing.
    trigger(zone, "GrimveilCageDoors", :on_timer, [:close, 0])
    Process.sleep(300)
    assert open?(zone, west) and open?(zone, east)

    # The timer of a door's one use closes that door (the first script instance's door).
    trigger(zone, "GrimveilCageDoors", :on_timer, [:close, 1])
    assert eventually(fn -> open?(zone, west) != open?(zone, east) end, 3_000)
  end

  test "the script is bound to the Cage Door" do
    assert {GrimveilCageDoors, nil} in BezgelorWorld.Script.Registry.lookup(:creature, @door)
  end

  test "the designed value" do
    assert GrimveilCageDoors.open_ms() == 600_000
  end
end
