defmodule BezgelorWorld.Scripts.BlightedTunnelPuzzleTest do
  @moduledoc """
  The Scientist puzzle of the Everstar Grove's Blighted Tunnel: its units were spawned and nothing
  used them. The three Exo-Lab Security Panels (52888-52890) did nothing, achievement 5269
  "Scientific Theory" was never awarded, nor 5282, without which the client keeps the panels
  inactive, and the Barkblight Scientist Door (59086) was not spawned, so its security panels
  (59084, 59085) had nothing to open (`Scripts.BlightedTunnelPuzzle`, `Scripts.BlightedTunnelControl`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Scripts.{BlightedTunnelControl, BlightedTunnelPuzzle}

  @left 52_888
  @center 52_889
  @inner_control 59_085
  @door 59_086
  @started 5282
  @solved 5269

  @control_at {-392.4718, -1012.589, -3765.373}
  @center_at {-393.9625, -1015.602, -3754.149}
  @left_at {-391.9409, -1015.602, -3761.189}
  @inner_at {-389.3053, -1012.842, -3774.565}
  @door_at {-396.1318, -1017.173, -3771.733}
  @away {-372.0, -1015.6, -3745.0}

  describe "the rule" do
    test "a panel switches itself and its neighbours; the center one alone lights all three" do
      dark = [false, false, false]
      assert BlightedTunnelPuzzle.switch(dark, 1) == [true, true, true]
      assert BlightedTunnelPuzzle.switch(dark, 0) == [true, true, false]

      assert dark |> BlightedTunnelPuzzle.switch(0) |> BlightedTunnelPuzzle.switch(2) == [
               true,
               false,
               true
             ]
    end

    test "the units are those of the client data" do
      for id <- BlightedTunnelPuzzle.panels() do
        assert {:ok, %{description: d}} = BezgelorData.Store.get_creature_full(id)
        assert d =~ "Scientist Puzzle"
      end

      assert {:ok, %{achievementTypeId: 12, worldZoneId: 1414}} =
               BezgelorData.Store.get_achievement(@solved)

      assert {:ok, %{achievementTypeId: 12}} = BezgelorData.Store.get_achievement(@started)
      assert BlightedTunnelControl.started_achievement() == @started
      assert BlightedTunnelPuzzle.open_ms() == 15_000
    end

    test "the scripts are bound to the Everstar Grove and its outer control" do
      assert {BlightedTunnelPuzzle, nil} in BezgelorWorld.Script.Registry.lookup(:map, 990)
    end
  end

  describe "in the tunnel" do
    setup do
      zone =
        start_zone(
          world_id: 990,
          instance_id: 905_000 + System.unique_integer([:positive]),
          scripts: [
            {:map, :all, BlightedTunnelPuzzle, nil},
            {:creature, [59_084], BlightedTunnelControl, nil}
          ]
        )

      {:ok, zone: zone}
    end

    defp player(zone, path, at) do
      id = 9_302_000 + System.unique_integer([:positive])
      {:ok, _} = Registry.register(BezgelorWorld.Progress.Registry, id, nil)

      guid =
        enter(zone, connection(),
          id: id,
          position: at,
          health: 10_000,
          character: [active_path: path, world_zone_id: 1416]
        )

      _ = collect_packets(300)
      guid
    end

    defp unit(zone, creature_id, at) do
      assert [%{entity: %{guid: guid}}] = creatures_of(zone, creature_id, at, 1.0)
      guid
    end

    defp auras(zone),
      do:
        for(
          {"BlightedTunnelPuzzle", {verb, _, spell}} <- actions(zone),
          verb in [:apply_aura, :remove_aura],
          do: {verb, spell}
        )

    test "a Scientist near the outer control starts the puzzle", %{zone: zone} do
      guid = player(zone, 2, @away)
      refute_received {:progress, {:scripted_grant, @started}}

      Instance.player_moved(zone, guid, @control_at, nil)
      assert_receive {:progress, {:scripted_grant, @started}}, 3_000
    end

    test "another path does not start it, and the panels do nothing for it", %{zone: zone} do
      guid = player(zone, 0, @away)
      Instance.player_moved(zone, guid, @control_at, nil)
      Instance.player_moved(zone, guid, @center_at, nil)
      Instance.activate_unit(zone, guid, unit(zone, @center, @center_at))
      Process.sleep(2_500)

      refute_received {:progress, {:scripted_grant, _}}
      assert auras(zone) == []
    end

    test "the center panel lights all three and solves the puzzle", %{zone: zone} do
      guid = player(zone, 2, @center_at)
      Instance.activate_unit(zone, guid, unit(zone, @center, @center_at))

      assert_receive {:progress, {:scripted_grant, @solved}}, 5_000

      assert Enum.sort(auras(zone)) == [
               apply_aura: 27_233,
               apply_aura: 27_234,
               apply_aura: 27_235
             ]
    end

    test "a side panel lights two, and using it again puts them out", %{zone: zone} do
      guid = player(zone, 2, @left_at)
      left = unit(zone, @left, @left_at)

      Instance.activate_unit(zone, guid, left)
      assert eventually(fn -> length(auras(zone)) == 2 end, 5_000)
      assert Enum.sort(auras(zone)) == [apply_aura: 27_233, apply_aura: 27_234]

      Instance.activate_unit(zone, guid, left)
      assert eventually(fn -> length(auras(zone)) == 4 end, 5_000)
      assert Enum.count(auras(zone), &match?({:remove_aura, _}, &1)) == 2
      refute_received {:progress, {:scripted_grant, @solved}}
    end

    test "the door stands shut; a security panel opens it, and it shuts again", %{zone: zone} do
      guid = player(zone, 1, @inner_at)
      door = unit(zone, @door, @door_at)
      refute Instance.get_creature(zone, door)[:door_open]

      Instance.activate_unit(zone, guid, unit(zone, @inner_control, @inner_at))
      assert eventually(fn -> Instance.get_creature(zone, door)[:door_open] == true end, 5_000)

      trigger(zone, "BlightedTunnelPuzzle", :on_timer, [:close, 1])
      assert eventually(fn -> Instance.get_creature(zone, door)[:door_open] != true end, 3_000)
    end
  end
end
