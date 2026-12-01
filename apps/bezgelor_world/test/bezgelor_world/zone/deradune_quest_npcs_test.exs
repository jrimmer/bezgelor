defmodule BezgelorWorld.Zone.DeraduneQuestNpcsTest do
  @moduledoc """
  Production reports 158 and 167 (Western Deradune, world 22).

  * Report 158, "Blood for Blood" 3170: the quest is handed in to Huntress Kezzia (9611) at its
    receiver location (WorldLocation2 6845, the map's "1"); her one capture stands 110 m off in the
    village, so the player stood on the marker and found nobody ("kezzia gone"). The generator now
    gives a receiver standing more than 50 m from the location a second spawn at it.
  * Report 167, "Maintaining One's Honor" 3166: the player opens Mercenary Prison Cage 9885 and then
    slays Firewalker Jarrok (9799), who had no spawn and no map marker. He now stands at the cage
    (a designed guess).
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.DesignedSpawns

  @kezzia 9_611
  @receiver_location 6_845
  @jarrok 9_799
  @cage 9_885

  test "Kezzia stands at the receiver location of Blood for Blood, as well as in the village" do
    {:ok, wl} = Store.get(:world_locations, @receiver_location)
    at = {wl.position0, wl.position1, wl.position2}
    spawns = DesignedSpawns.for_world(22)

    assert [kezzia] = Enum.filter(spawns, &(&1.creature_id == @kezzia and &1.quest_id == 3170))
    assert dist(List.to_tuple(kezzia.position), at) <= 5.0
  end

  test "Firewalker Jarrok has a spawn beside the cage that holds him" do
    spawns = DesignedSpawns.for_world(22)

    assert [jarrok] = Enum.filter(spawns, &(&1.creature_id == @jarrok))
    assert jarrok.quest_id == 3166

    {:ok, %{creature_spawns: captured}} = Store.get_creature_spawns(22)
    cage = Enum.find(captured, &(&1.creature_id == @cage))

    assert cage
    assert dist(List.to_tuple(jarrok.position), List.to_tuple(cage.position)) <= 6.0
  end

  defp dist({ax, ay, az}, {bx, by, bz}),
    do: :math.sqrt(:math.pow(ax - bx, 2) + :math.pow(ay - by, 2) + :math.pow(az - bz, 2))
end
