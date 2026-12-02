defmodule BezgelorWorld.Travel.LiftRiderTest do
  @moduledoc """
  A player riding a lift (`BezgelorWorld.Zone.Lifts`) sends SetPlatform(lift) and positions relative
  to it. Through the real handler (the test process is the connection): the zone keeps the world
  position, the movement check does not reject the ride, and a platform that is no lift is left alone.
  """
  use BezgelorDb.DataCase

  alias BezgelorDb.{Accounts, Characters, Realms}
  alias BezgelorProtocol.{Connection, PacketWriter}
  alias BezgelorProtocol.Handler.{CharacterSelectHandler, EntityCommandHandler, WorldEntryHandler}
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor, Lifts}

  @world 625
  @start {10.0, 20.0, 30.0}
  @lift_guid 0x4000_0F77
  @other_unit 0x4000_0F78

  setup do
    {:ok, account} =
      Accounts.create_account("lift#{System.unique_integer([:positive])}@test.com", "password123")

    realm =
      List.first(Realms.list_realms()) ||
        elem(Realms.create_realm(%{name: "LiftRealm", address: "127.0.0.1", port: 24000, type: :pve}), 1)

    {x, y, z} = @start

    {:ok, character} =
      Characters.create_character(account.id, %{
        realm_id: realm.id,
        name: "Lifttester#{System.unique_integer([:positive])}",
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

    on_exit(fn -> InstanceSupervisor.stop_instance(@world, 1) end)

    state = %Connection{
      connection_type: :world,
      state: :authenticated,
      buffer: <<>>,
      session_data: %{account_id: account.id}
    }

    {:reply_multi_world_encrypted, _, state} = CharacterSelectHandler.handle(<<character.id::little-64>>, state)
    {:reply_multi_world_encrypted, _, state} = WorldEntryHandler.handle(<<>>, state)

    # A lift in the zone (the pit lift's record, standing at the start).
    {:ok, lift} = Lifts.build(@lift_guid, hd(Lifts.for_world(990)))
    lift = %{lift | bottom: @start, top: {x, y + 30.0, z}, yaw: 0.0}
    :sys.replace_state(GenServer.whereis(Instance.via_tuple(@world, 1)), &Map.put(&1, :lifts, %{@lift_guid => lift}))

    {:ok, state: state}
  end

  defp packet(commands) do
    writer =
      PacketWriter.new() |> PacketWriter.write_uint32(1) |> PacketWriter.write_uint32(length(commands))

    commands
    |> Enum.reduce(writer, fn
      {:platform, id}, w -> w |> PacketWriter.write_bits(1, 5) |> PacketWriter.write_uint32(id)
      {:position, {x, y, z}}, w ->
        w
        |> PacketWriter.write_bits(2, 5)
        |> PacketWriter.write_vector3({x, y, z})
        |> PacketWriter.write_bits(0, 1)
    end)
    |> PacketWriter.to_binary()
  end

  defp send_packet(state, commands) do
    {:ok, state} = EntityCommandHandler.handle(packet(commands), state)
    state
  end

  defp zone_position(state) do
    {:ok, entity} = Instance.get_entity({@world, 1}, state.session_data.entity_guid)
    entity.position
  end

  test "a rider's relative position is the lift's place plus the offset; stepping off gives the world back", %{state: state} do
    state = send_packet(state, [{:platform, @lift_guid}, {:position, {1.0, 0.5, 0.0}}])
    {x, y, z} = zone_position(state)
    {sx, sy, sz} = @start
    # The lift's yaw is 0: the offset is added as it is.
    assert_in_delta x, sx + 1.0, 1.0e-3
    assert_in_delta y, sy + 0.5, 1.0e-3
    assert_in_delta z, sz, 1.0e-3

    # Off: SetPlatform 0 and a world position.
    state = send_packet(state, [{:platform, 0}, {:position, {12.0, 20.0, 31.0}}])
    assert zone_position(state) == {12.0, 20.0, 31.0}
  end

  test "a platform that is no lift (a mount, a vehicle) is left alone", %{state: state} do
    state = send_packet(state, [{:platform, @other_unit}, {:position, {2.0, 20.0, 31.0}}])
    assert zone_position(state) == {2.0, 20.0, 31.0}
  end

  test "a position too large to be relative is the world's, even while the client's platform is a lift", %{state: state} do
    state = send_packet(state, [{:platform, @lift_guid}, {:position, {0.5, 0.0, 0.5}}])
    state = send_packet(state, [{:position, {11.0, 20.0, 30.0}}])
    assert zone_position(state) == {11.0, 20.0, 30.0}
  end
end
