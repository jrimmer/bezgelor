defmodule BezgelorCore.ZoneTest do
  use ExUnit.Case, async: true

  alias BezgelorCore.Zone

  doctest BezgelorCore.Zone

  # CharacterCreationStart: Nexus (Veteran) 3, PreTutorial (Novice) 4.
  @veteran 3
  @novice 4
  @exile 167
  @dominion 166

  describe "starting_location/3 (NexusForever starting locations, by race)" do
    test "Veteran Aurin and Mordesh Exiles start in Everstar Grove, Humans and Granok in Northern Wilds" do
      assert %{world_id: 990, zone_id: 1417} = Zone.starting_location(@veteran, @exile, 4)
      assert %{world_id: 990} = Zone.starting_location(@veteran, @exile, 16)
      assert %{world_id: 426, zone_id: 648} = Zone.starting_location(@veteran, @exile, 1)
      assert %{world_id: 426} = Zone.starting_location(@veteran, @exile, 3)
    end

    test "Veteran Chua and Draken start on Crimson Isle, Cassians and Mechari in Levian Bay" do
      assert %{world_id: 870, zone_id: 1236} = Zone.starting_location(@veteran, @dominion, 13)
      assert %{world_id: 870} = Zone.starting_location(@veteran, @dominion, 5)
      assert %{world_id: 1387, zone_id: 1411} = Zone.starting_location(@veteran, @dominion, 1)
      assert %{world_id: 1387} = Zone.starting_location(@veteran, @dominion, 12)
    end

    test "Novice Exiles start on the arkship, Novice Dominion in the New Player Experience" do
      for race <- [1, 3, 4, 16], do: assert(%{world_id: 1537, zone_id: 4813} = Zone.starting_location(@novice, @exile, race))
      for race <- [1, 5, 12, 13], do: assert(%{world_id: 3460} = Zone.starting_location(@novice, @dominion, race))
    end
  end

  test "every starting location names a real WorldZone of its world, not a placeholder" do
    for start <- [0, 3, 4, 5], faction <- [@exile, @dominion], race <- [1, 3, 4, 5, 12, 13, 16] do
      %{zone_id: zone_id} = Zone.starting_location(start, faction, race)
      assert zone_id > 100, "start #{start}, faction #{faction}, race #{race}: zone #{zone_id}"
    end
  end
end
