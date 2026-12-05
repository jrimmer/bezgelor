defmodule BezgelorWorld.Travel.TrustChecksTest do
  @moduledoc """
  The server's checks on what the client claims, through the real handlers
  (the test process is the player's connection): movement speed and distance
  (`BezgelorProtocol.MovementCheck`) and the WorldZone worked out from the
  position (`BezgelorProtocol.WorldZone`), on a small world with a zone map the
  test writes.
  """
  use BezgelorDb.DataCase

  import ExUnit.CaptureLog

  alias BezgelorDb.{Accounts, Characters, Realms}
  alias BezgelorWorld.ZoneMapFixture, as: Fixture
  alias BezgelorProtocol.{Connection, MovementCheck, Teleport}
  alias BezgelorProtocol.Handler.{CharacterSelectHandler, EntityCommandHandler}
  alias BezgelorProtocol.Handler.{MovementControlAckHandler, WorldEntryHandler, ZoneChangeHandler}
  alias BezgelorWorld.DayOne.Wire
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  # QuestTestIsland: a small real world with no creature spawns.
  @world 625
  @start {10.0, 20.0, 30.0}

  # WorldZones: 29 (top level) and its child 121; 647 elsewhere, a child of 596; 1234 unrelated.
  @west 29
  @subzone 121
  @east 647
  @east_parent 596
  @unrelated 1234

  @tmp Path.join(System.tmp_dir!(), "bezgelor_trust_checks_#{System.unique_integer([:positive])}")

  setup do
    # The zone map: grid 64, 64 (x and z 0..512); cell 0 (x 0..32) zone 29, cell 1
    # (x 32..64) zone 647.
    Fixture.write(@tmp, "QuestTestIsland", %{{64, 64} => %{0 => @west, 1 => @east}})
    previous_dir = Application.get_env(:bezgelor_data, :terrain_dir)
    previous_trust = Application.get_env(:bezgelor_protocol, :trust_checks)
    Application.put_env(:bezgelor_data, :terrain_dir, @tmp)

    {:ok, account} =
      Accounts.create_account(
        "trust#{System.unique_integer([:positive])}@test.com",
        "password123"
      )

    realm =
      List.first(Realms.list_realms()) ||
        elem(
          Realms.create_realm(%{
            name: "TrustRealm",
            address: "127.0.0.1",
            port: 24000,
            type: :pve
          }),
          1
        )

    {x, y, z} = @start

    {:ok, character} =
      Characters.create_character(account.id, %{
        realm_id: realm.id,
        name: "Trusttester#{System.unique_integer([:positive])}",
        sex: 0,
        race: 1,
        class: 1,
        faction_id: 167,
        world_id: @world,
        world_zone_id: 0,
        location_x: x,
        location_y: y,
        location_z: z
      })

    on_exit(fn ->
      InstanceSupervisor.stop_instance(@world, 1)
      restore(:bezgelor_data, :terrain_dir, previous_dir)
      restore(:bezgelor_protocol, :trust_checks, previous_trust)
      File.rm_rf!(@tmp)
    end)

    state = %Connection{
      connection_type: :world,
      state: :authenticated,
      buffer: <<>>,
      session_data: %{account_id: account.id}
    }

    {:ok, state: log_in(state, character)}
  end

  defp restore(app, key, nil), do: Application.delete_env(app, key)
  defp restore(app, key, value), do: Application.put_env(app, key, value)

  defp trust(opts), do: Application.put_env(:bezgelor_protocol, :trust_checks, opts)

  defp log_in(state, character) do
    {:reply_multi_world_encrypted, _packets, state} =
      CharacterSelectHandler.handle(<<character.id::little-64>>, state)

    {:reply_multi_world_encrypted, entry, state} = WorldEntryHandler.handle(<<>>, state)
    assert {:server_player_entered_world, _} = List.last(entry)
    state
  end

  defp move(state, position) do
    case EntityCommandHandler.handle(Wire.move(1, position), state) do
      {:ok, state} -> {:ok, state}
      {:reply_multi_world_encrypted, packets, state} -> {:rejected, packets, state}
    end
  end

  # Walk to `to` in steps of `step` m (each well inside the distance budget).
  defp walk(state, to, step \\ 1.0) do
    {fx, fy, fz} = state.session_data.entity.position
    {tx, ty, tz} = to
    d = :math.sqrt((tx - fx) ** 2 + (tz - fz) ** 2)
    n = max(ceil(d / step), 1)

    Enum.reduce(1..n, state, fn i, state ->
      f = i / n
      {:ok, state} = move(state, {fx + (tx - fx) * f, fy + (ty - fy) * f, fz + (tz - fz) * f})
      state
    end)
  end

  defp zone_position(state), do: Instance.get_entity({@world, 1}, state.session_data.entity_guid)

  defp position(state), do: state.session_data.entity.position

  describe "movement" do
    test "a normal walk passes", %{state: state} do
      log = capture_log(fn -> state |> walk({20.0, 20.0, 30.0}) |> walk({15.0, 20.0, 35.0}) end)
      refute log =~ "[MoveCheck]"
    end

    test "a speed hack is logged and allowed in :log mode", %{state: state} do
      trust(movement: [mode: :log])

      log =
        capture_log(fn ->
          assert {:ok, state} = move(state, {400.0, 20.0, 30.0})
          assert position(state) == {400.0, 20.0, 30.0}
          assert MovementCheck.totals(state.session_data).violations == 1
        end)

      assert log =~ "[MoveCheck]"
      assert log =~ "moved 390.0 m"
      assert log =~ "allowed (log mode)"
    end

    test "a speed hack is put back in :reject mode, with the correction", %{state: state} do
      trust(movement: [mode: :reject])
      guid = state.session_data.entity_guid

      log =
        capture_log(fn ->
          assert {:rejected, packets, state} = move(state, {400.0, 20.0, 30.0})

          assert Enum.map(packets, &elem(&1, 0)) ==
                   [
                     :server_movement_control_remove,
                     :server_entity_command,
                     :server_movement_control
                   ]

          # The entity command puts the player's own unit back where it was.
          {:server_entity_command, command} = Enum.at(packets, 1)
          assert <<^guid::little-32, _::binary>> = command
          assert position(state) == @start
          assert {:ok, %{position: @start}} = zone_position(state)

          # Until the client acknowledges the control, what it sends is ignored.
          assert {:ok, held} = move(state, {401.0, 20.0, 30.0})
          assert position(held) == @start
          {:ok, state} = MovementControlAckHandler.handle(<<1::little-32>>, held)
          assert {:ok, state} = move(state, {11.0, 20.0, 30.0})
          assert position(state) == {11.0, 20.0, 30.0}
        end)

      assert log =~ "put back"
    end

    test "a teleport the server makes passes", %{state: state} do
      trust(movement: [mode: :reject])

      log =
        capture_log(fn ->
          {:ok, _packets, state} =
            Teleport.teleport_to(state, %{world_id: @world, position: {300.0, 20.0, 300.0}})

          {:ok, state} = MovementControlAckHandler.handle(<<1::little-32>>, state)
          assert {:ok, state} = move(state, {301.0, 20.0, 300.0})
          assert position(state) == {301.0, 20.0, 300.0}

          # A move the zone makes itself (a ForcedMove: Gate's blink, a knockback).
          {:noreply, state} = Connection.handle_info({:server_moved, {320.0, 20.0, 300.0}}, state)
          assert {:ok, state} = move(state, {321.0, 20.0, 300.0})
          assert position(state) == {321.0, 20.0, 300.0}
        end)

      refute log =~ "[MoveCheck]"
    end

    test "the speed the zone reports and a dash widen the budget", %{state: state} do
      session = state.session_data
      assert MovementCheck.allowed_speed(session) == 10.0
      {:noreply, state} = Connection.handle_info({:speed_property, 100, 1.5}, state)
      assert MovementCheck.allowed_speed(state.session_data) == 15.0
      {:noreply, mounted} = Connection.handle_info({:control_unit, 0x6000_0001, :mount}, state)
      {:noreply, mounted} = Connection.handle_info({:speed_property, 191, 1.5}, mounted)
      assert MovementCheck.allowed_speed(mounted.session_data) == 45.0
    end
  end

  describe "zone" do
    # The walks here take no time; the movement check has its own tests above.
    setup do
      trust(movement: [mode: :off])
      :ok
    end

    test "the zone at world entry is the map's, and walking over a border changes it", %{
      state: state
    } do
      # The character was stored with no zone (0): the map puts it in the west zone.
      assert state.session_data.zone_id == @west

      assert state.session_data.zone_triggers ==
               BezgelorWorld.TriggerManager.load_zone_triggers(@west)

      state = walk(state, {40.0, 20.0, 30.0})
      assert state.session_data.zone_id == @east
      assert state.session_data.previous_zone_id == @west

      assert state.session_data.zone_triggers ==
               BezgelorWorld.TriggerManager.load_zone_triggers(@east)

      state = walk(state, {20.0, 20.0, 30.0})
      assert state.session_data.zone_id == @west
    end

    test "a lying client report doesn't change it; a subzone or parent report is taken", %{
      state: state
    } do
      log =
        capture_log(fn ->
          {:ok, state} = ZoneChangeHandler.handle(Wire.zone_change(@west, @unrelated), state)
          assert state.session_data.zone_id == @west

          # A child of the map's zone (an interior the terrain doesn't show).
          {:ok, state} = ZoneChangeHandler.handle(Wire.zone_change(@west, @subzone), state)
          assert state.session_data.zone_id == @subzone
          # Moving within the parent zone keeps the subzone; leaving it doesn't.
          state = walk(state, {25.0, 20.0, 30.0})
          assert state.session_data.zone_id == @subzone
          state = walk(state, {40.0, 20.0, 30.0})
          assert state.session_data.zone_id == @east

          # A report that agrees changes nothing; one that claims the west zone from the east is ignored.
          {:ok, state} = ZoneChangeHandler.handle(Wire.zone_change(@subzone, @east), state)
          assert state.session_data.zone_id == @east
          {:ok, state} = ZoneChangeHandler.handle(Wire.zone_change(@east, @west), state)
          assert state.session_data.zone_id == @east

          # A parent of the map's zone (the player is in it too) is taken, until the map's
          # zone comes back at the next lookup.
          {:ok, state} = ZoneChangeHandler.handle(Wire.zone_change(@east, @east_parent), state)
          assert state.session_data.zone_id == @east_parent
          state = walk(state, {45.0, 20.0, 30.0})
          assert state.session_data.zone_id == @east
        end)

      assert log =~ "client reports zone #{@unrelated}, the server has #{@west}"
      assert log =~ "ignored"
    end

    # A teleport whose location names its zone (a recall to a bind point, `/c tp`, `/stuck`) set the session's
    # zone to it before the position was applied: where that is the map's zone the move read as no change,
    # and the player was never entered into it (no EnterZone credit; the zone instance kept the zone it came
    # from). "Helping Hamhorn" (7118): its call reaches players in Belabog Containment Camp (1756), and
    # `/c tp quest 7118` names Mayor Hamhorn's spawn zone, District Falls (1805), which the map gives there.
    test "a teleport within the world to a location that names the map's zone enters that zone", %{
      state: state
    } do
      assert state.session_data.zone_id == @west
      guid = state.session_data.entity_guid

      capture_log(fn ->
        {:ok, _packets, state} =
          Teleport.teleport_to(state, %{
            world_id: @world,
            zone_id: @east,
            position: {40.0, 20.0, 30.0}
          })

        assert state.session_data.zone_id == @east
        assert state.session_data.previous_zone_id == @west

        assert state.session_data.zone_triggers ==
                 BezgelorWorld.TriggerManager.load_zone_triggers(@east)

        # The zone instance was told: the player's entity is in the east zone there too.
        BezgelorWorld.TestHelpers.wait_until(fn ->
          match?({:ok, %{zone_id: @east}}, Instance.get_entity({@world, 1}, guid)) or
            match?(%{zone_id: @east}, Instance.get_entity({@world, 1}, guid))
        end)

        # The client's report of the zone it arrived in agrees and changes nothing.
        {:ok, state} = MovementControlAckHandler.handle(<<1::little-32>>, state)
        {:ok, state} = ZoneChangeHandler.handle(Wire.zone_change(@west, @east), state)
        assert state.session_data.zone_id == @east
      end)
    end

    # A destination's zone given as information (`world_zone`: an objective teleport, an Eldan teleporter) is the
    # arrival zone only in a world without a zone map (the Transit to Palaver Point, test/travel/teleport_test.exs).
    # Here the map works it out, and a spawn zone equal to the map's would read the arrival as no change.
    test "a teleport from another world names its destination's zone: the map's zone is still entered", %{
      state: state
    } do
      on_exit(fn -> InstanceSupervisor.stop_instance(170, 1) end)

      capture_log(fn ->
        {:ok, _packets, state} =
          Teleport.teleport_to(state, %{world_id: 170, position: {1.0, 2.0, 3.0}})

        {:reply_multi_world_encrypted, _, state} = WorldEntryHandler.handle(<<>>, state)

        {:ok, _packets, state} =
          Teleport.teleport_to(state, %{
            world_id: @world,
            position: {40.0, 20.0, 30.0},
            world_zone: @east
          })

        # The spawn names no zone: the entry's move finds it on the map and enters it.
        assert state.session_data.pending_teleport.location.zone_id == 0

        {:reply_multi_world_encrypted, _, state} = WorldEntryHandler.handle(<<>>, state)
        assert state.session_data.zone_id == @east
        assert state.session_data.previous_zone_id == 0
      end)
    end

    test "source :client trusts the report, as before", %{state: state} do
      trust(movement: [mode: :off], zone: [source: :client])

      capture_log(fn ->
        {:ok, state} = ZoneChangeHandler.handle(Wire.zone_change(@west, @unrelated), state)
        assert state.session_data.zone_id == @unrelated
      end)
    end
  end
end
