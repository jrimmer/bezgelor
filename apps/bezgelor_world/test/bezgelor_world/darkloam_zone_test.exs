defmodule BezgelorWorld.DarkloamZoneTest do
  @moduledoc """
  "Grave Robbery" (quest 6662, level 8, Exile, Western Celestion): "Enter Darkloam Hole" (objective 12569) is
  EnterZone 1606, the upper cave of Darkloam Hole, a cave below Darkloam Hollow (1578), which is all the
  terrain map gives there. The quest comes by a call (CommunicatorMessages 3078) when "Moodie Necropsy" (6661)
  is done, so players often take it inside the cave.

  The cave has a deeper chamber, 2399 (also "Darkloam Hole", the same parent 4686): its marker WorldLocation2
  37142 stands 8 m from 1606's marker 51098, among the Darkloam Graves the quest digs up. The server's marker
  guess of an interior (the nearest zoned marker) put a player the client had reported in 1606 into 2399
  there, and the client, still in 1606, reported nothing more: the step never counted.

  Positions are the data's: the markers (WorldLocation2) and the captured Darkloam Grave objects (Creature2
  30871). The tests need the generated Eastern zone map (`BEZGELOR_TERRAIN_DIR`) and skip without it.
  """
  use ExUnit.Case, async: false

  alias BezgelorData.ZoneMap
  alias BezgelorProtocol.WorldZone

  @world 51
  @hollow 1578
  @upper_cave 1606
  @chamber 2399

  # The cave mouth: the objective's marker (WorldLocation2 41465).
  @mouth {1832.988525, -984.932373, -2263.185791}
  # A Darkloam Grave 15 m from 2399's marker 37142 (1699.8, -1001.5, -2298.8) and 24 m from 1606's 51098.
  @grave_by_chamber_marker {1699.6, -1004.1, -2283.9}
  # Another grave, beside 1606's marker 51098 (1707.8, -1001.5, -2300.8).
  @grave_by_cave_marker {1722.9, -1001.2, -2306.9}
  # A marker of the chamber (WorldLocation2 42620).
  @chamber_marker {1659.3, -1018.6, -2353.0}
  # The Moodie Focus Reliquary of "Relic Calling" (6663), in the chamber (WorldLocation2 23907, a marker of
  # the hollow: the markers alone guess nothing there).
  @reliquary {1643.502808, -1019.862427, -2353.371338}
  # Darkloam Hollow above the cave: a Darkloam Gatherer's spawn, no cave marker within 40 m.
  @hollow_above {1792.0, -944.0, -2264.0}

  defp map?, do: ZoneMap.available?(@world)

  defp state(position, zone_id) do
    %{
      session_data: %{
        world_id: @world,
        entity: %{position: position},
        zone_id: zone_id,
        character_name: "Tester"
      }
    }
  end

  defp walk(state, positions), do: Enum.reduce(positions, state, &WorldZone.moved(&2, &1))

  defp zone(state), do: state.session_data.zone_id

  @tag :terrain
  test "the map gives Darkloam Hollow everywhere in the cave; the markers guess 1606 or 2399" do
    if map?() do
      for position <- [@mouth, @grave_by_chamber_marker, @grave_by_cave_marker, @reliquary],
          do: assert({:ok, @hollow} = ZoneMap.zone_at(@world, position))

      assert {:ok, @upper_cave} = WorldZone.interior_at(@world, @mouth, @hollow)
      assert {:ok, @upper_cave} = WorldZone.interior_at(@world, @grave_by_cave_marker, @hollow)
      assert {:ok, @chamber} = WorldZone.interior_at(@world, @grave_by_chamber_marker, @hollow)
      assert {:ok, @chamber} = WorldZone.interior_at(@world, @chamber_marker, @hollow)
      # Siblings: neither is inside the other.
      refute @upper_cave in WorldZone.ancestors(@chamber)
      refute @chamber in WorldZone.ancestors(@upper_cave)
    end
  end

  @tag :terrain
  test "the client's report of the upper cave holds among the graves, by the chamber's marker too" do
    if map?() do
      in_cave = WorldZone.reported(state(@mouth, @hollow), @hollow, @upper_cave)
      assert zone(in_cave) == @upper_cave

      deeper = walk(in_cave, [@grave_by_cave_marker, @grave_by_chamber_marker])
      assert zone(deeper) == @upper_cave
    end
  end

  @tag :terrain
  test "the client confirming the zone the markers found makes it the client's word" do
    if map?() do
      # Walking in: the markers at the mouth put the player in 1606 before the client's report.
      guessed = walk(state(@hollow_above, @hollow), [@mouth])
      assert zone(guessed) == @upper_cave

      confirmed = WorldZone.reported(guessed, @hollow, @upper_cave)
      assert zone(walk(confirmed, [@grave_by_chamber_marker])) == @upper_cave
    end
  end

  @tag :terrain
  test "the client's report of the chamber is taken; its report of the hollow takes the player out" do
    if map?() do
      in_cave = WorldZone.reported(state(@mouth, @hollow), @hollow, @upper_cave)

      chamber =
        in_cave
        |> walk([@grave_by_chamber_marker, @reliquary])
        |> WorldZone.reported(@upper_cave, @chamber)

      assert zone(chamber) == @chamber

      out = chamber |> walk([@mouth, @hollow_above]) |> WorldZone.reported(@chamber, @hollow)
      assert zone(out) == @hollow
    end
  end

  @tag :terrain
  test "with no report, the markers still guess (a teleport or a log-in among the graves)" do
    if map?() do
      assert zone(walk(state(@hollow_above, @hollow), [@grave_by_chamber_marker])) == @chamber
      assert zone(walk(state(@hollow_above, @hollow), [@grave_by_cave_marker])) == @upper_cave
    end
  end

  @tag :terrain
  test "arriving from another world: the report made while loading wins over the guess" do
    if map?() do
      # The client's report comes while the world loads (the session has no world yet) ...
      loading = %{session_data: %{world_id: nil, zone_id: nil, character_name: "Tester"}}
      loading = WorldZone.reported(loading, 0, @upper_cave)

      # ... then the world entry puts the player at the grave by the chamber's marker (the saved or
      # spawn zone, here the hollow), works the zone out and checks the report.
      entered =
        loading
        |> update_in([:session_data], fn s ->
          Map.merge(s, %{
            world_id: @world,
            entity: %{position: @grave_by_chamber_marker},
            zone_id: @hollow,
            zone_reported: false,
            zone_probe: nil
          })
        end)
        |> WorldZone.moved(@grave_by_chamber_marker)
        |> WorldZone.arrived(nil)

      assert zone(entered) == @upper_cave
      assert zone(walk(entered, [{1701.0, -1003.0, -2290.0}])) == @upper_cave
    end
  end
end
