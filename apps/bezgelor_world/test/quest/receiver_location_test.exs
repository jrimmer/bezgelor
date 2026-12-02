defmodule BezgelorWorld.Quest.ReceiverLocationTest do
  @moduledoc """
  Player reports on Positive Probability (5843, Auroria): after Golthox falls at Mozyk Henge the quest's
  marker points there, and Preceptor Alpha is not at it. The quest's receiver location is WorldLocation2
  42622 at the henge; its alternate receiver location 9796 is the hub, where the capture has Preceptor
  Alpha 13746, 490 m away. `tools/designed_spawns/generate.py` took a receiver at the alternate location
  for one at the hand-in, so 26070, the Preceptor Alpha of this hand-in (Creature2 questIdReceive 5843,
  no visibility prerequisite, no captured spawn), stood nowhere. The quest's own receiver location now
  needs a receiver near it, whatever stands at the alternates.
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.DesignedSpawns
  alias BezgelorWorld.Quest.Relations
  alias BezgelorWorld.Zone.VisibilityGates

  @positive_probability 5843
  @preceptor_alpha 26_070
  @hub_preceptor_alpha 13_746
  @receiver_location 42_622
  @alternate_location 9_796

  test "the quest is handed in at Mozyk Henge, and in the hub as an alternate" do
    {:ok, quest} = Store.get_quest(@positive_probability)

    assert (Map.get(quest, :WorldLocation2IdReceiver) || Map.get(quest, :worldLocation2IdReceiver)) ==
             @receiver_location

    assert Map.get(quest, :worldLocation2IdAltReceiver00) == @alternate_location
    assert @preceptor_alpha in Relations.receivers(@positive_probability)
    assert @hub_preceptor_alpha in Relations.receivers(@positive_probability)
    assert VisibilityGates.gate(@preceptor_alpha) in [nil, 0]
  end

  test "Preceptor Alpha stands at the quest's receiver location" do
    at = location(@receiver_location)

    assert [preceptor] =
             Enum.filter(DesignedSpawns.for_world(22), &(&1.creature_id == @preceptor_alpha))

    assert preceptor.quest_id == @positive_probability
    assert dist(List.to_tuple(preceptor.position), at) <= 10.0
  end

  test "Into Augment Facility X426 (5823): the Caretaker shown for its hand-in stands at its receiver location" do
    # The same rule: the Caretaker 0 (26054) is captured 156 m from the receiver location 19460, and
    # the copies at the alternates did not count for it. 26056 is the copy shown once 5823 is achieved.
    at = location(19_460)

    assert Enum.any?(
             DesignedSpawns.for_world(51),
             &(&1.creature_id == 26_056 and &1.quest_id == 5823 and
                 dist(List.to_tuple(&1.position), at) <= 10.0)
           )
  end

  defp location(id) do
    {:ok, wl} = Store.get(:world_locations, id)
    {wl.position0, wl.position1, wl.position2}
  end

  defp dist({ax, ay, az}, {bx, by, bz}),
    do: :math.sqrt(:math.pow(ax - bx, 2) + :math.pow(ay - by, 2) + :math.pow(az - bz, 2))
end
