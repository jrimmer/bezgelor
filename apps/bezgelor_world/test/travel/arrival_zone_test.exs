defmodule BezgelorWorld.Travel.ArrivalZoneTest do
  @moduledoc """
  The zone a player arrives in, in a world the server has no zone map for (the instances): the instance start's
  WorldLocation2 zone goes with the teleport, and the zone the client reports while the world loads (when the
  session has no world yet) is kept for the world entry (`BezgelorProtocol.WorldZone.arrived/2`) instead of being
  dropped. The end-to-end case is test/e2e/expedition_entry_session_test.exs.
  """
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias BezgelorProtocol.WorldZone
  alias BezgelorWorld.Instances

  # Fragment Zero (world 3180) has no zone map; its start (WorldLocation2 48725) is in zone 4619.
  @fragment_zero 3180

  defp loading_state(zone_id) do
    # A teleport's map entry: the destination zone is known, the session has no world until the entry.
    %{session_data: %{world_id: nil, zone_id: zone_id, entity_guid: nil, character_name: "Probe"}}
  end

  defp entered_state(state), do: update_in(state.session_data, &Map.put(&1, :world_id, @fragment_zero))

  test "a report made while the world loads is kept, and the world entry enters that zone" do
    state = quiet(fn -> WorldZone.reported(loading_state(0), 0, 4619) end)
    assert state.session_data.zone_reported_while_loading == 4619

    state = quiet(fn -> WorldZone.arrived(entered_state(state), 0) end)
    assert state.session_data.zone_id == 4619
    refute Map.has_key?(state.session_data, :zone_reported_while_loading)
  end

  test "the teleport's own zone comes first, and a report of zone 0 is not kept" do
    state = quiet(fn -> WorldZone.reported(loading_state(4620), 4620, 0) end)
    refute Map.has_key?(state.session_data, :zone_reported_while_loading)

    state = quiet(fn -> WorldZone.arrived(entered_state(state), 4619) end)
    assert state.session_data.zone_id == 4619
  end

  test "no zone and no report: nothing is entered" do
    state = entered_state(loading_state(0))
    assert WorldZone.arrived(state, 0).session_data.zone_id == 0
  end

  test "the entrance of an instance carries the zone of its start's WorldLocation2" do
    assert {:ok, location} = Instances.destination(%{character_id: 990_001}, %{world_id: @fragment_zero, position: :entrance})
    assert location.zone_id == 4619
    for i <- Instances.list(), i.world_id == @fragment_zero, do: Instances.force_reset(i.key)
  end

  defp quiet(fun) do
    {result, _log} = with_log(fun)
    result
  end
end
