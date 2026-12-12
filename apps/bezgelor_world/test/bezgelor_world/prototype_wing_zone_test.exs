defmodule BezgelorWorld.PrototypeWingZoneTest do
  @moduledoc """
  "An Eerie Eldan Glow" (quest 6881, Dominion, Southern Ellevar): "Find the Prototype Recombination Wing"
  (objective 12991) is EnterZone 1695, the wing, a zone inside Bio-Mech Complex AH47 Level Two (1701,
  parent chain 1701, 1702, 407, 1693, 75). Both lie under the terrain, where the map of world 22 gives
  zone 405, a zone of another branch (405, 2888, 328, 75).

  Walking in, the markers put the player in Level Two (1701, WorldLocation2 25493 at the wing's door) and
  the client reports the wing (1695) at the door. The report was checked only against the map's 405, and
  the wing's nearest marker there (25639) is 12.7 m away and not the nearest, so it was ignored; the client
  reports a zone only when it changes, so the step never counted (production: 46 such reports in four days,
  none taken). A zone inside the interior the session is already in is a subzone of where the player is.

  Positions are the data's: the markers (WorldLocation2) and the door where the client's report came. The
  tests need the generated Western zone map (`BEZGELOR_TERRAIN_DIR`) and skip without it.
  """
  use ExUnit.Case, async: false

  alias BezgelorData.ZoneMap
  alias BezgelorProtocol.WorldZone

  @world 22
  @map_zone 405
  @level_two 1701
  @wing 1695
  # Bio-Mech Complex AH47 Level One (1698): a sibling branch under 1693, not inside Level Two.
  @level_one 1698

  # The wing's door, where the client reports 1695 (10.1 m from 1701's marker 25493, 12.7 m from 1695's 25639).
  @door {-2910.3, -951.0, -2507.5}
  # Inside the wing, 6.7 m from its marker 26012.
  @in_wing {-2905.7, -952.1, -2570.0}

  defp map?, do: ZoneMap.available?(@world)

  defp state(position, zone_id, extra \\ %{}) do
    %{
      session_data:
        Map.merge(
          %{
            world_id: @world,
            entity: %{position: position},
            zone_id: zone_id,
            character_name: "Tester"
          },
          extra
        )
    }
  end

  defp zone(state), do: state.session_data.zone_id

  @tag :terrain
  test "the map gives zone 405 at the wing's door; the wing is a subzone of Level Two" do
    if map?() do
      assert {:ok, @map_zone} = ZoneMap.zone_at(@world, @door)
      assert @level_two in WorldZone.ancestors(@wing)
      refute @map_zone in WorldZone.ancestors(@wing)
    end
  end

  @tag :terrain
  test "in Level Two (from the markers), the client's report of the wing at its door is taken" do
    if map?() do
      in_level_two = state(@door, @level_two, %{zone_interior: true, zone_reported: false})
      wing = WorldZone.reported(in_level_two, @level_two, @wing)
      assert zone(wing) == @wing

      # Deeper in, the wing holds.
      assert zone(WorldZone.moved(wing, @in_wing)) == @wing
    end
  end

  @tag :terrain
  test "in Level Two (from the client's report), the report of the wing is taken" do
    if map?() do
      in_level_two = state(@door, @level_two, %{zone_interior: true, zone_reported: true})
      assert zone(WorldZone.reported(in_level_two, @level_two, @wing)) == @wing
    end
  end

  @tag :terrain
  test "a report of a zone outside the interior the player is in is still ignored" do
    if map?() do
      in_level_two = state(@door, @level_two, %{zone_interior: true, zone_reported: false})
      assert zone(WorldZone.reported(in_level_two, @level_two, @level_one)) == @level_two

      # In the map's zone (no interior), a subzone of another branch is not taken either.
      in_map_zone = state(@door, @map_zone, %{zone_interior: false})
      assert zone(WorldZone.reported(in_map_zone, @map_zone, @wing)) == @map_zone
    end
  end
end
