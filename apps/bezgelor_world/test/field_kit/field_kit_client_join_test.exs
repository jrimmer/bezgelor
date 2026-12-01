defmodule BezgelorWorld.FieldKitClientJoinTest do
  @moduledoc """
  The Field Kit's join reply as the real client takes it (bez-9l2w): the bytes
  `BezgelorWorld.Handler.FieldKitHandler` sends for a ClientICCommChannelJoin go through the
  client's own unpack function and its own message handler (0x140630930 for ServerICCommChannelJoin,
  0x140630cd0 for ServerICCommChannelJoinResult), against a channel pending under the key
  `ICCommLib.JoinChannel("BezgelorFieldKit", Global)` stores. The test asserts the flag
  `channel:IsReady()` reads (channel + 0x2c) and the join-result callback the client would run.

  What is the client's code and what is built around it: `Client.ic_channel` in
  tools/community/oracle/oracle.py.
  """
  use BezgelorDb.DataCase, async: false
  @moduletag no_client_data: :database
  @needs_client not BezgelorProtocol.ClientOracle.available?() &&
                  "needs the game client and the oracle"
  @moduletag :client_oracle

  alias BezgelorProtocol.{ClientOracle, Opcode, PacketReader, PacketWriter}
  alias BezgelorProtocol.Packets.World.ICComm
  alias BezgelorWorld.Handler.FieldKitHandler

  @name "BezgelorFieldKit"
  @global 1

  setup do
    {account, character} = account_with_character()

    state = %{
      session_data: %{
        account_id: account.id,
        character_id: character.id,
        character_name: character.name
      }
    }

    {:ok, state: state}
  end

  # The bytes of ICCommLib.JoinChannel(name, type): type 3 bits, guild id uint64, wide name (42
  # bytes for this name, as the client's own pack function 0x1400877a0 writes it).
  defp join_payload(name, type) do
    PacketWriter.new()
    |> PacketWriter.write_bits(type, 3)
    |> PacketWriter.write_bits(0, 64)
    |> PacketWriter.write_wide_string(name)
    |> PacketWriter.to_binary()
  end

  defp channel_id_of(payload) do
    {:ok, _type, r} = PacketReader.read_bits(PacketReader.new(payload), 3)
    {:ok, id, _} = PacketReader.read_bits(r, 64)
    id
  end

  defp server_join_reply(state) do
    assert byte_size(join_payload(@name, @global)) == 42

    {:reply_world_encrypted, opcode, payload, state} =
      FieldKitHandler.join(join_payload(@name, @global), state)

    {opcode, payload, state}
  end

  @tag skip: @needs_client
  test "the opcode we send is the one the client's table and switch call ServerICCommChannelJoin" do
    # Opcode.to_integer is what the connection puts on the wire.
    assert Opcode.to_integer(:server_ic_comm_channel_join) == 0x0548
    assert ClientOracle.message_name(:server_ic_comm_channel_join) == "ServerICCommChannelJoin"
    assert Opcode.to_integer(:server_ic_comm_channel_join_result) == 0x0547

    assert ClientOracle.message_name(:server_ic_comm_channel_join_result) ==
             "ServerICCommChannelJoinResult"
  end

  @tag skip: @needs_client
  test "the client's handler takes our join reply: parsed fields, ready flag, id and callback",
       %{state: state} do
    {opcode, payload, state} = server_join_reply(state)
    assert opcode == :server_ic_comm_channel_join
    channel_id = state.session_data.field_kit.channel_id
    assert channel_id == channel_id_of(payload)

    assert {:ok, r} = ClientOracle.ic_channel(opcode, payload, @global, @name)

    # What the client's unpack function read: type, 16 characters of name, the id.
    assert %{"type" => @global, "name" => @name, "name_len" => 16, "channel_id" => ^channel_id} =
             r["parsed"]

    assert r["hresult"] == 0
    assert r["consumed_bits"] <= r["total_bits"] and r["total_bits"] - r["consumed_bits"] < 8

    # What its handler did: the channel is ready (IsReady() true), it holds our id, and the
    # join-result callback runs with 5 (Join).
    assert r["handler_ran"] == true
    assert r["ready"] == 1
    assert r["channel_id_stored"] == channel_id
    assert [%{"result" => 5}] = r["callbacks"]
  end

  @tag skip: @needs_client
  test "the harness is not vacuous: another name, case or type is not matched by the client",
       %{state: state} do
    {opcode, payload, _state} = server_join_reply(state)

    for {type, name} <- [
          {@global, "bezgelorfieldkit"},
          {@global, "BezgelorFieldKi"},
          {@global, "BezgelorFieldKit "},
          {2, @name}
        ] do
      assert {:ok, r} = ClientOracle.ic_channel(opcode, payload, type, name)
      assert r["ready"] == 0, "channel #{inspect({type, name})} must not match"
      assert r["callbacks"] == []
    end
  end

  @tag skip: @needs_client
  test "ServerICCommChannelJoinResult is not needed: the join reply alone fires the callback with Join",
       %{state: state} do
    # The join reply sets ready and runs the callback with 5 by itself. A Join result on top
    # (0x140630cd0 sets ready = (result == 5) and calls back with the result) changes nothing.
    {opcode, payload, _} = server_join_reply(state)

    assert {:ok, %{"callbacks" => [%{"result" => 5}], "ready" => 1}} =
             ClientOracle.ic_channel(opcode, payload, @global, @name)

    result =
      PacketWriter.new()
      |> PacketWriter.write_bits(@global, 3)
      |> PacketWriter.write_bits(ICComm.join_result(:join), 4)
      |> PacketWriter.write_wide_string(@name)
      |> PacketWriter.to_binary()

    assert {:ok, r} =
             ClientOracle.ic_channel(:server_ic_comm_channel_join_result, result, @global, @name)

    assert %{"ready" => 1, "callbacks" => [%{"result" => 5}]} = r
    assert %{"name" => @name, "result" => 5} = r["parsed"]
  end

  @tag skip: @needs_client
  test "a refused channel is answered with BadName, which the client's handler reports as 4",
       %{state: state} do
    {:reply_world_encrypted, opcode, payload, _} =
      FieldKitHandler.join(join_payload("SomeRaidAddon", @global), state)

    assert opcode == :server_ic_comm_channel_join_result

    assert {:ok, r} = ClientOracle.ic_channel(opcode, payload, @global, "SomeRaidAddon")
    assert r["ready"] == 0
    assert [%{"result" => 4}] = r["callbacks"]
  end

  describe "the reply is sent again until the client speaks" do
    test "while the client has sent nothing, the same bytes; after its first message, nothing",
         %{state: state} do
      {_opcode, payload, state} = server_join_reply(state)
      channel_id = state.session_data.field_kit.channel_id

      assert [{:server_ic_comm_channel_join, ^payload}] =
               FieldKitHandler.resend(state, channel_id, payload)

      request = ~s({"v":1,"id":1,"op":"hello","args":{"version":"1.1.2"}})

      message =
        PacketWriter.new()
        |> PacketWriter.write_bits(channel_id, 64)
        |> PacketWriter.write_bits(1, 32)
        |> PacketWriter.write_string(request)
        |> PacketWriter.write_wide_string("")
        |> PacketWriter.to_binary()

      {:reply_multi_world_encrypted, _, state} = FieldKitHandler.message(message, state)
      assert FieldKitHandler.resend(state, channel_id, payload) == []
    end

    test "a closed channel is not resent", %{state: state} do
      {_opcode, payload, state} = server_join_reply(state)
      channel_id = state.session_data.field_kit.channel_id
      state = %{state | session_data: Map.delete(state.session_data, :field_kit)}
      assert FieldKitHandler.resend(state, channel_id, payload) == []
    end

    test "the join schedules its resends in the connection's own process", %{state: state} do
      {_opcode, payload, state} = server_join_reply(state)
      channel_id = state.session_data.field_kit.channel_id

      assert_receive {:run, _from, _ref, fun}, 2_000
      assert {:ok, [{:server_ic_comm_channel_join, ^payload}], _} = fun.(state)
      assert channel_id == channel_id_of(payload)
    end
  end
end
