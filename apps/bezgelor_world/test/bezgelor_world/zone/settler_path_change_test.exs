defmodule BezgelorWorld.Zone.SettlerPathChangeTest do
  @moduledoc """
  Owner retest E1 (2026-11-30, vm1): a character that took up the Settler path in the zone it stood in
  saw no resource nodes ("F does nothing"): the zone spawns a Settler's nodes only when the player
  enters the zone, and `/c path activate settler` (the path request `{:force_change, 1}`) did not.
  No character on vm1 had the Settler path at all (character_paths held one Explorer row), so the
  nodes were never made. A player who picks the path in the zone now has its nodes at once.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Zone.Instance

  @needs_client_data not BezgelorData.DataDir.available?() && "needs the extracted client data"

  # Settler's Reach hub, Northern Wilds (world 426): a settler resource place (17542).
  @resource_place {4041.0, -728.0, -5424.0}
  @node_creature 25_492

  defp zone(world_id),
    do: start_zone(world_id: world_id, instance_id: 850_000 + System.unique_integer([:positive]))

  defp nodes(zone), do: creatures_of(zone, @node_creature, @resource_place, 40.0)

  @tag skip: @needs_client_data
  test "taking up the Settler path in the zone spawns its resource nodes" do
    zone = zone(426)
    guid = enter(zone, connection(), id: 91_001, position: @resource_place, character: [level: 5])

    assert nodes(zone) == [], "the nodes stood there before any Settler came"

    # The zone the client reports (Settler's Reach, 595) is what picks the path's episode.
    Instance.path(zone, guid, {:zone, 595})
    Instance.path(zone, guid, {:force_change, 1})

    assert eventually(fn -> nodes(zone) != [] end, 3_000),
           "no Settler resource node after the path was taken up"
  end
end
