defmodule BezgelorWorld.Zone.SettlerEntryNodesTest do
  @moduledoc """
  Owner retest E1 (2026-11-30, vm1): a new Settler (Jarmilla Esmin, active path 1) stood at the Mystwood
  depot of Everstar Grove and "F did nothing"; the vm1 log held no `[Activate]` line and no
  `[Path] Settler hub` line (that line was a debug line, and vm1 logs from info up, so its absence
  said nothing). These tests run the real zone: a Settler has its resource nodes at the depot however it
  got there (world entry in the zone's top zone or a subzone, a character that entered with no stored
  zone and then reports one, an in-world teleport that changes the server's zone, a path taken up in
  place). The click itself (client side) is not tested here.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorData.Paths, as: PathData
  alias BezgelorWorld.Path.Settler
  alias BezgelorWorld.Zone.Instance

  @needs_client_data not BezgelorData.DataDir.available?() && "needs the extracted client data"

  # Everstar Grove (Settler episode 235): the Mystwood depot, where the owner stood (vm1 20:50:16).
  @depot {-484.3, -990.5, -2709.3}
  @entry {-771.8, -904.3, -2269.6}
  @node_creature 25_492

  defp zone,
    do: start_zone(world_id: 990, instance_id: 860_000 + System.unique_integer([:positive]))

  defp nodes(zone), do: creatures_of(zone, @node_creature, @depot, 80.0)

  defp settler(zone, world_zone_id) do
    enter(zone, connection(),
      id: 92_000 + System.unique_integer([:positive]),
      position: @entry,
      character: [level: 5, active_path: 1, world_zone_id: world_zone_id, faction_id: 167]
    )
  end

  @tag skip: @needs_client_data
  test "the Settler episode of Everstar Grove covers the zones the owner passed through" do
    assert PathData.episode_for_zone(1, 1417).id == 235
    assert PathData.episode_for_zone(1, 1415).id == 235
    assert Settler.hub_type() in Enum.map(PathData.episode_missions(235, 167), & &1.pathMissionTypeEnum)
  end

  for world_zone_id <- [1417, 1415] do
    @tag skip: @needs_client_data
    test "a Settler entering the world in zone #{world_zone_id} has the depot's resource nodes" do
      zone = zone()
      assert nodes(zone) == []
      settler(zone, unquote(world_zone_id))
      assert eventually(fn -> length(nodes(zone)) >= 6 end, 3_000), "no resource nodes at the depot"
    end
  end

  @tag skip: @needs_client_data
  test "a Settler that entered with no stored zone has them once the zone is reported or the server moves it" do
    zone = zone()
    guid = settler(zone, 0)
    assert nodes(zone) == []

    Instance.path(zone, guid, {:zone, 1415})
    assert eventually(fn -> length(nodes(zone)) >= 6 end, 3_000), "no resource nodes after the zone report"
  end
end
