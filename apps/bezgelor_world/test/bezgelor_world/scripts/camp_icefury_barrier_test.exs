defmodule BezgelorWorld.Scripts.CampIcefuryBarrierTest do
  @moduledoc """
  Production reports 22, 36, 58, 59, 145, 308 (bez-ujtb): the Barrier Control Panel of Camp
  Icefury did nothing and the invisible fence door was never spawned, so the client kept its
  own closed prop in the camp's perimeter. The door is now spawned from the captured data,
  shut, and using the panel opens it (`BezgelorWorld.Scripts.CampIcefuryBarrier`).

  The panel is two map props back to back on the fence line (1121016 and 866696); the capture
  has a unit for the first only, so the face on the players' side was a bare prop no one could
  select (found in a client test). A designed unit now stands on the second
  (`designed_scenery.json`).
  """
  use BezgelorWorld.ScriptCase, async: false
  @moduletag :no_client_data
  @needs_client_data not BezgelorData.DataDir.available?() && "needs the extracted client data"

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Scripts.CampIcefuryBarrier

  @panel 12_653
  @door 16_799
  @panel_at {4488.759, -700.9755, -5182.195}
  # The other face of the panel: map prop 866696, on the side the camp's players stand.
  @near_panel_at {4488.677, -700.975, -5182.163}
  @near_prop 866_696
  @far_prop 1_121_016
  @door_at {4488.422, -701.4929, -5188.58}
  @beside {4488.0, -701.0, -5180.0}

  setup do
    id = 70_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    zone =
      start_zone(
        world_id: 426,
        instance_id: 800_000 + System.unique_integer([:positive]),
        scripts: [{:map, :all, CampIcefuryBarrier, nil}]
      )

    {:ok, id: id, zone: zone}
  end

  defp open?(zone, door), do: Instance.get_creature(zone, door)[:door_open] == true

  @tag skip: @needs_client_data
  test "the fence door stands shut; using the panel opens it, and it closes again", %{
    id: id,
    zone: zone
  } do
    guid = enter(zone, connection(), id: id, position: @beside, health: 10_000)
    collect_packets(200)

    assert [%{entity: %{guid: panel}}] = creatures_of(zone, @panel, @panel_at, 0.05)
    assert [%{entity: %{guid: door}}] = creatures_of(zone, @door, @door_at, 1.0)
    refute open?(zone, door)

    Instance.activate_unit(zone, guid, panel)
    assert eventually(fn -> open?(zone, door) end, 5_000)

    # The timer of that one use closes it.
    trigger(zone, "CampIcefuryBarrier", :on_timer, [:close, 1])
    assert eventually(fn -> not open?(zone, door) end, 3_000)
  end

  @tag skip: @needs_client_data
  test "a timer of an earlier use does not close the door again", %{id: id, zone: zone} do
    guid = enter(zone, connection(), id: id, position: @beside, health: 10_000)
    collect_packets(200)

    assert [%{entity: %{guid: panel}}] = creatures_of(zone, @panel, @panel_at, 0.05)
    assert [%{entity: %{guid: door}}] = creatures_of(zone, @door, @door_at, 1.0)

    Instance.activate_unit(zone, guid, panel)
    assert eventually(fn -> open?(zone, door) end, 5_000)

    # (use 1 is the latest: a timer made for another use finds a newer one and does nothing)
    trigger(zone, "CampIcefuryBarrier", :on_timer, [:close, 0])
    Process.sleep(500)
    assert open?(zone, door)
  end

  @tag skip: @needs_client_data
  test "both faces of the panel are units, each drawn in place of its own map prop" do
    {:ok, defs, _designed} = BezgelorWorld.Zone.Creatures.world_spawn_defs(426)
    panels = Enum.filter(defs, &(&1.creature_id == @panel))

    assert panels |> Enum.map(& &1[:active_prop_id]) |> Enum.sort() == [@near_prop, @far_prop]
    assert BezgelorWorld.Zone.SpawnOverlap.overlaps(panels) == []
  end

  @tag skip: @needs_client_data
  test "the panel on the players' side of the fence opens the door", %{id: id, zone: zone} do
    guid = enter(zone, connection(), id: id, position: @beside, health: 10_000)
    collect_packets(200)

    assert [%{entity: %{guid: panel}} = unit] = creatures_of(zone, @panel, @near_panel_at, 0.05)
    assert unit.spawn_def[:active_prop_id] == @near_prop
    assert [%{entity: %{guid: door}}] = creatures_of(zone, @door, @door_at, 1.0)
    refute open?(zone, door)

    Instance.activate_unit(zone, guid, panel)
    assert eventually(fn -> open?(zone, door) end, 5_000)
  end

  test "the script is bound to Northern Wilds" do
    assert {CampIcefuryBarrier, nil} in BezgelorWorld.Script.Registry.lookup(:map, 426)
  end

  test "the designed value" do
    assert CampIcefuryBarrier.open_ms() == 600_000
  end
end
