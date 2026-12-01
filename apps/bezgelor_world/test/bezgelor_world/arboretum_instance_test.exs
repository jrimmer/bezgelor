defmodule BezgelorWorld.ArboretumInstanceTest do
  @moduledoc """
  Quest 6438 ("The Serum is the Life") on the live zone instance: the prerequisite 14313 (InSubZone 1477) is
  evaluated on the zone's own player unit, so the zone the protocol layer found (the Arboretum's 2571, inside
  1477) has to reach the unit, however the player arrived.
  """
  use BezgelorWorld.ScriptCase, async: false
  @needs_client_data not BezgelorData.DataDir.available?() && "needs the extracted client data"
  @moduletag :no_client_data

  alias BezgelorWorld.Spell.Prerequisite
  alias BezgelorWorld.Zone.Instance

  @giver {-172.4, -1119.0, -3174.4}
  # The prerequisite of 6438 (zone 1477) and the zone the client reports inside it.
  @prerequisite 14_313

  defp zone(world_id),
    do: start_zone(world_id: world_id, instance_id: 850_000 + System.unique_integer([:positive]))

  defp zone_blame?(zone, guid) do
    {:ok, snap} = Instance.command_snapshot(zone, guid)
    {:ok, reasons} = BezgelorWorld.Why.Quest.blockers(6438, snap)
    Enum.any?(reasons, &(&1.text =~ "Exo-Lab 71"))
  end

  defp in_arboretum?(zone, guid) do
    {:ok, snap} = Instance.command_snapshot(zone, guid)
    {snap.unit[:world_zone_id], Prerequisite.met?(@prerequisite, snap.unit)}
  end

  @tag skip: @needs_client_data
  test "a player whose stored zone is Elderoot Refuge is in the Arboretum once the protocol layer says 2571" do
    zone = zone(990)

    guid =
      enter(zone, connection(),
        id: 38,
        position: @giver,
        character: [level: 3, world_zone_id: 1416]
      )

    assert {1416, false} = in_arboretum?(zone, guid)

    Instance.zone_entered(zone, guid, 2571)
    assert {2571, true} = in_arboretum?(zone, guid)
  end

  @tag skip: @needs_client_data
  test "/c why does not blame the zone for a player in the Arboretum" do
    zone = zone(990)

    guid =
      enter(zone, connection(),
        id: 39,
        position: @giver,
        character: [level: 3, world_zone_id: 1416]
      )

    assert zone_blame?(zone, guid),
           "a player in Elderoot Refuge should be told the quest is only in the Arboretum"

    Instance.zone_entered(zone, guid, 2571)
    refute zone_blame?(zone, guid)
  end
end
