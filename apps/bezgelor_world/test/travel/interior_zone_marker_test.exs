defmodule BezgelorWorld.Travel.InteriorZoneMarkerTest do
  @moduledoc """
  A client's ClientZoneChange to an interior the zone map cannot show (bez-7p7s, "Making
  Contact" 6969: EnterZone 376, "Enter the Augmentation Chamber", a chamber about 340 m below the
  terrain). The map gives the chamber's cells to the zone above it (4848 on world 51), and
  WorldZone 376 is on another branch of the parents (376 -> 1710 -> 1778, 4848 -> 1778), so the
  report was ignored and the objective never credited. The chamber's marker 26540 stands at the
  place the report comes from: a report of that zone is taken there and ignored elsewhere.
  """
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias BezgelorData.Terrain
  alias BezgelorProtocol.WorldZone
  alias BezgelorWorld.ZoneMapFixture, as: Fixture

  @world 51
  # Augmentation Chamber (WorldZone 376) and the zone the map gives its cells (4848).
  @chamber 376
  @map_zone 4848
  # WorldLocation2 26540 (world 51, WorldZone 376), where the bot's place for the chamber stood.
  @marker {2810.0, -1303.0, -1433.0}
  # Ground 60 m from the marker, where the map and the chamber agree on nothing.
  @away {2810.0, -965.0, -1433.0}
  # 32 m cell (x 2800..2832, z -1440..-1408) of the 512 m block gx 69, gz 61 (map origin 64 * 512).
  @grid {69, 61}
  @cell 55

  setup do
    dir =
      Path.join(
        System.tmp_dir!(),
        "bezgelor_interior_marker_#{System.unique_integer([:positive])}"
      )

    Fixture.write(dir, Terrain.map_name(@world), %{@grid => %{@cell => @map_zone}})

    previous = Application.get_env(:bezgelor_data, :terrain_dir)
    Application.put_env(:bezgelor_data, :terrain_dir, dir)
    # The markers' map zones are worked out once per world; this map is not the real one.
    :persistent_term.erase({WorldZone, :zoned_markers, @world})

    on_exit(fn ->
      :persistent_term.erase({WorldZone, :zoned_markers, @world})

      if previous,
        do: Application.put_env(:bezgelor_data, :terrain_dir, previous),
        else: Application.delete_env(:bezgelor_data, :terrain_dir)

      File.rm_rf!(dir)
    end)

    :ok
  end

  defp state(position) do
    %{
      session_data: %{
        world_id: @world,
        zone_id: @map_zone,
        entity_guid: nil,
        entity: %{position: position}
      }
    }
  end

  test "the map puts the marker in the map's zone, and the chamber is not on its branch" do
    assert BezgelorData.ZoneMap.zone_at(@world, @marker) == {:ok, @map_zone}
    refute @map_zone in WorldZone.ancestors(@chamber)
    refute @chamber in WorldZone.ancestors(@map_zone)
  end

  test "a report of the chamber is taken where its marker stands" do
    state = WorldZone.reported(state(@marker), @map_zone, @chamber)

    assert state.session_data.zone_id == @chamber
  end

  # "Making Contact" after 1.1.1: the camp's pad lands the player on the chamber's exit marker 26540. Coming
  # from Camp Viridian (1710, the chamber's parent, a zone the map gave), the server kept 1710: the interior
  # it found lies inside the session's zone. It is the chamber now, without waiting for the client's report.
  test "landing on the chamber's marker from the camp puts the player in the chamber" do
    from_camp = put_in(state(@marker).session_data[:zone_id], 1710)
    landed = WorldZone.moved(from_camp, @marker)

    assert landed.session_data.zone_id == @chamber
  end

  test "a report of the chamber is ignored away from its markers" do
    log =
      capture_log(fn ->
        state = WorldZone.reported(state(@away), @map_zone, @chamber)
        assert state.session_data.zone_id == @map_zone
      end)

    assert log =~ "client reports zone #{@chamber}"
    assert log =~ "ignored"
  end
end
