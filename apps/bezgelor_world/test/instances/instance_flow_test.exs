defmodule BezgelorWorld.Instances.FlowTest do
  @moduledoc """
  Instanced maps end to end through the real handlers (F4/F7): character
  select and world entry, entering an instance (GM command, portal), its own
  spawns, re-entry, leaving to the return location, relogging inside, resets,
  lockouts from an encounter kill, unloading with nothing left behind, and the
  memory an instance costs. The test process is the player's connection.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.TestHelpers

  alias BezgelorCore.EntityId
  alias BezgelorDb.{Accounts, Characters, Realms}
  alias BezgelorProtocol.{Connection, Teleport}
  alias BezgelorProtocol.Handler.{CharacterSelectHandler, WorldEntryHandler}
  alias BezgelorWorld.Instances
  alias BezgelorWorld.Instances.{Commands, Manager}
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor, WorldSupervisor}

  # A small open world without spawns to start from.
  @open 625
  @efte 3404
  @ga 1462

  setup do
    {:ok, account} = Accounts.create_account("inst#{System.unique_integer([:positive])}@test.com", "password123")

    realm =
      List.first(Realms.list_realms()) ||
        elem(Realms.create_realm(%{name: "InstRealm", address: "127.0.0.1", port: 24000, type: :pve}), 1)

    {:ok, character} =
      Characters.create_character(account.id, %{
        realm_id: realm.id,
        name: "Insttester#{System.unique_integer([:positive])}",
        sex: 0,
        race: 1,
        class: 1,
        faction_id: 167,
        level: 25,
        world_id: @open,
        world_zone_id: 0,
        location_x: 10.0,
        location_y: 20.0,
        location_z: 30.0
      })

    on_exit(fn ->
      for {world, id} <- [{@open, 1}] ++ Enum.map(Instances.list(), & &1.key) do
        Instances.force_reset({world, id})
        InstanceSupervisor.stop_instance(world, id)
      end
    end)

    state = %Connection{connection_type: :world, state: :authenticated, buffer: <<>>, session_data: %{account_id: account.id}}
    {:ok, character: character, state: state}
  end

  defp log_in(state, character) do
    {:reply_multi_world_encrypted, [{:server_world_enter, _} | _] = packets, state} =
      CharacterSelectHandler.handle(<<character.id::little-64>>, state)

    {packets, enter_world(state)}
  end

  defp enter_world(state) do
    {:reply_multi_world_encrypted, packets, state} = WorldEntryHandler.handle(<<>>, state)
    assert {:server_player_entered_world, _} = List.last(packets)
    # The instance occupancy cast reaches the Manager before the next call.
    _ = Manager.call(:list)
    state
  end

  # ServerChangeWorld's world id (15 bits).
  defp world_of(packets) do
    {:server_world_enter, <<low, high, _::binary>>} = List.keyfind(packets, :server_world_enter, 0)
    Bitwise.band(low + high * 256, 0x7FFF)
  end

  defp tick(ms_from_now), do: Manager.call({:tick, System.monotonic_time(:millisecond) + ms_from_now})

  test "enter an expedition, its own spawns, leave to where you were; the empty instance unloads leaving nothing",
       %{character: character, state: state} do
    {_, state} = log_in(state, character)
    assert state.session_data.zone_key == {@open, 1}

    {packets, state} = Commands.run(["enter", "#{@efte}"], state)
    assert world_of(packets) == @efte
    assert {:server_instance_settings, _} = List.keyfind(packets, :server_instance_settings, 0)
    assert state.session_data.instance_id > 1
    # The return location is the spot we left.
    assert %{world_id: @open, position: {10.0, 20.0, 30.0}} = state.session_data.instance_return
    assert %{world_id: @open} = BezgelorDb.Instances.get_return(character.id)

    state = enter_world(state)
    key = state.session_data.zone_key
    assert {@efte, id} = key
    assert id == state.session_data.instance_id
    assert Instance.player_count(key) == 1
    # The capture's phase 0 stands from the start (the exit portal, Captain Weir and three
    # crew); the ship's other rooms appear as the public event begins their phases.
    assert Instance.info(key).creature_count == 5
    # At the instance's entrance (WorldLocation2 50210).
    {:ok, entity} = Instance.get_entity(key, EntityId.player(character.id))
    assert_in_delta elem(entity.position, 0), -438.36, 0.1

    assert [%{key: ^key, kind: :expedition, owner: {:solo, cid}, occupants: occupants}] = Instances.list()
    assert cid == character.id
    assert Map.keys(occupants) == [character.id]

    # Re-entering (a second ClientEnteredWorld) leaves one registration.
    state = enter_world(state)
    assert Instance.player_count(key) == 1

    # A teleport within the instance keeps it.
    {:ok, _packets, state} = Teleport.teleport_to(state, %{world_id: @efte, position: {-420.0, -845.0, 120.0}})
    state = enter_world(state)
    assert state.session_data.zone_key == key

    # Leave: back at the open-world spot, the return location forgotten.
    {packets, state} = Commands.run(["leave"], state)
    assert world_of(packets) == @open
    state = enter_world(state)
    assert state.session_data.zone_key == {@open, 1}
    {:ok, back} = Instance.get_entity({@open, 1}, EntityId.player(character.id))
    assert back.position == {10.0, 20.0, 30.0}
    assert BezgelorDb.Instances.get_return(character.id) == nil
    refute Map.has_key?(state.session_data, :instance_return)

    # Empty: still there until the unload timer runs out, then gone, with its
    # world supervisor.
    tick(1_000)
    assert Instances.list() != []
    tick(Instances.Rules.empty_unload_ms() + 1_000)
    assert Instances.list() == []
    wait_until(fn -> BezgelorWorld.ProcessLookup.whereis(BezgelorWorld.ZoneRegistry, key) == nil end)
    wait_until(fn -> WorldSupervisor.whereis(@efte) == nil end)
  end

  test "/c leave takes a player out of Fragment Zero at once; /c stuck at its start does too (reports 600, 606)",
       %{character: character, state: state} do
    {_, state} = log_in(state, character)

    {packets, state} = Commands.run(["enter", "3180"], state)
    assert world_of(packets) == 3180
    state = enter_world(state)
    assert {3180, _} = state.session_data.zone_key

    {packets, state} = BezgelorWorld.Instances.Leave.run([], state)
    assert world_of(packets) == @open
    state = enter_world(state)
    assert state.session_data.zone_key == {@open, 1}
    {:ok, back} = Instance.get_entity({@open, 1}, EntityId.player(character.id))
    assert back.position == {10.0, 20.0, 30.0}

    # In the open world it refuses and moves nobody.
    {packets, state} = BezgelorWorld.Instances.Leave.run([], state)
    assert [{:server_chat, _}] = packets

    # Back in, standing at the start: /c stuck leads out (the zone has the connection leave).
    previous = Application.get_env(:bezgelor_world, :stuck)
    Application.put_env(:bezgelor_world, :stuck, wait_ms: 50)
    on_exit(fn -> Application.put_env(:bezgelor_world, :stuck, previous || []) end)
    BezgelorWorld.Stuck.Cooldowns.clear(character.id)

    {_packets, state} = Commands.run(["enter", "3180"], state)
    state = enter_world(state)
    key = state.session_data.zone_key
    assert {:ok, _} = Instance.stuck_start(key, EntityId.player(character.id), %{bind: nil})
    assert_receive {:run, _zone, _ref, fun}, 2_000
    {:ok, packets, state} = fun.(state)
    assert world_of(packets) == @open
    state = enter_world(state)
    assert state.session_data.zone_key == {@open, 1}
  end

  test "log out inside, log back in inside; after a GM reset, log in at the return location",
       %{character: character, state: state} do
    {_, state} = log_in(state, character)
    {_packets, state} = Commands.run(["enter", "#{@efte}"], state)
    state = enter_world(state)
    key = state.session_data.zone_key

    # Log out (back to character select) and in again: same instance.
    state = Connection.leave_world(state)
    _ = Manager.call(:list)
    assert %{instance_world_id: @efte, logged_out_at: %DateTime{}} = BezgelorDb.Instances.get_return(character.id)

    {packets, state} = log_in(state, character)
    assert world_of(packets) == @efte
    assert state.session_data.zone_key == key
    assert Instance.player_count(key) == 1

    # The GM resets it: the player is sent out (in its connection: {:run, ...}).
    state = Connection.leave_world(state)
    :ok = Instances.force_reset(key)

    {packets, state} = log_in(state, character)
    assert world_of(packets) == @open
    assert state.session_data.zone_key == {@open, 1}
  end

  test "a player inside is sent out by a GM reset", %{character: character, state: state} do
    {_, state} = log_in(state, character)
    {_packets, state} = Commands.run(["enter", "#{@efte}"], state)
    state = enter_world(state)
    key = state.session_data.zone_key

    :ok = Instances.force_reset(key)
    assert_receive {:run, _from, _ref, fun}, 2_000
    {:ok, packets, state} = fun.(state)
    assert world_of(packets) == @open
    state = enter_world(state)
    assert state.session_data.zone_key == {@open, 1}
    wait_until(fn -> BezgelorWorld.ProcessLookup.whereis(BezgelorWorld.ZoneRegistry, key) == nil end, 5_000)
  end

  test "resets: an occupied instance isn't reset; an empty one is, and the next entry is a new instance",
       %{character: character, state: state} do
    {_, state} = log_in(state, character)
    {_packets, state} = Commands.run(["enter", "#{@efte}"], state)
    state = enter_world(state)
    key = state.session_data.zone_key

    assert [{:server_instance_reset_result, <<_, flags>>}] = Instances.reset(state, :all)
    # Success bit (bit 15) off: the instance is in use.
    assert Bitwise.band(flags, 0x80) == 0

    {_packets, state} = Commands.run(["leave"], state)
    state = enter_world(state)
    assert [{:server_instance_reset_result, <<_, flags>>}] = Instances.reset(state, :all)
    assert Bitwise.band(flags, 0x80) == 0x80
    wait_until(fn -> BezgelorWorld.ProcessLookup.whereis(BezgelorWorld.ZoneRegistry, key) == nil end)

    {_packets, state} = Commands.run(["enter", "#{@efte}"], state)
    state = enter_world(state)
    assert state.session_data.zone_key != key
  end

  test "a raid boss kill saves the players inside until the weekly reset; the saved instance comes back without it",
       %{character: character, state: state} do
    {_, state} = log_in(state, character)
    {_packets, state} = Commands.run(["enter", "#{@ga}", "veteran"], state)
    state = enter_world(state)
    {@ga, id} = key = state.session_data.zone_key

    # The research's boss spawns at veteran (Experiment X-89, 49198).
    [boss] =
      Instance.creatures_in_range(key, {-1147.05, -111.38, -520.53}, 30.0)
      |> Enum.filter(&(&1.entity.creature_id == 49_198))

    player = EntityId.player(character.id)
    {:ok, :killed, _} = Instance.damage_creature(key, boss.entity.guid, player, boss.entity.max_health + 1)

    wait_until(fn -> BezgelorDb.Instances.lockout(character.id, @ga, 1) != nil end)
    lockout = BezgelorDb.Instances.lockout(character.id, @ga, 1)
    assert lockout.instance_id == id
    assert length(lockout.encounters) == 1
    assert DateTime.compare(lockout.expires_at, DateTime.utc_now()) == :gt
    assert Date.day_of_week(lockout.expires_at) == 3

    # /raidinfo lists it.
    assert [{:server_raid_info_response, <<1::little-32, _::binary>>}] = Instances.raid_info(character.id)

    # Leave and let it unload; entering again recreates the same instance
    # without the boss.
    {_packets, state} = Commands.run(["leave"], state)
    state = enter_world(state)
    tick(Instances.Rules.empty_unload_ms() + 1_000)
    wait_until(fn -> BezgelorWorld.ProcessLookup.whereis(BezgelorWorld.ZoneRegistry, key) == nil end)

    {_packets, state} = Commands.run(["enter", "#{@ga}", "veteran"], state)
    state = enter_world(state)
    assert state.session_data.zone_key == key

    assert Instance.creatures_in_range(key, {-1147.05, -111.38, -520.53}, 30.0)
           |> Enum.filter(&(&1.entity.creature_id == 49_198)) == []
  end

  test "an instance costs well under a few MB; many come and go without leaks", %{character: character, state: state} do
    {_, state} = log_in(state, character)
    {_packets, state} = Commands.run(["enter", "#{@efte}"], state)
    state = enter_world(state)
    key = state.session_data.zone_key
    pid = BezgelorWorld.ProcessLookup.whereis(BezgelorWorld.ZoneRegistry, key)
    :erlang.garbage_collect(pid)
    {:memory, bytes} = Process.info(pid, :memory)
    IO.puts("\n[instance memory] Evil from the Ether instance (#{Instance.info(key).creature_count} creatures): #{div(bytes, 1024)} KiB")
    assert bytes < 16 * 1024 * 1024

    processes = length(Process.list())
    {_packets, state} = Commands.run(["leave"], state)
    _state = enter_world(state)

    # Ten more instances (GM joins through the Manager), then all unload.
    for _ <- 1..10 do
      {:ok, _} = Manager.call({:resolve, %{character_id: System.unique_integer([:positive]), group_id: nil, world_id: @efte,
                                          kind: :expedition, difficulty: 0, max_players: 5, lockout: :none}})
    end

    assert length(Instances.list()) == 11
    # Their reservations lapse (nobody loaded in), then the empty instances unload.
    tick(Instances.Rules.reservation_ms() + 1_000)
    assert length(Instances.list()) == 11
    tick(Instances.Rules.reservation_ms() + Instances.Rules.empty_unload_ms() + 2_000)
    assert Instances.list() == []
    wait_until(fn -> WorldSupervisor.whereis(@efte) == nil end, 5_000)
    wait_until(fn -> length(Process.list()) <= processes + 2 end, 5_000)
  end
end
