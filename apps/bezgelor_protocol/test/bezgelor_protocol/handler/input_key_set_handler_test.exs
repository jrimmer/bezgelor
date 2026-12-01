defmodule BezgelorProtocol.Handler.InputKeySetHandlerTest do
  @moduledoc """
  Keybindings are saved and come back (bez-wk8o, production report 30): BiInputKeySet from the
  client replaces a stored set, ClientRequestInputKeySet answers from storage, ClientSetInputKeySet
  chooses the set ServerPlayerCreate sends. The client's own parser and packer check the bytes in
  `client_oracle/input_key_set_packets_test.exs`.
  """
  use BezgelorDb.DataCase

  alias BezgelorDb.{Characters, InputKeySets, WriteBehind}
  alias BezgelorProtocol.Handler.InputKeySetHandler
  alias BezgelorProtocol.Packets.World.{BiInputKeySet, ServerPlayerCreate}
  alias BezgelorProtocol.{PacketReader, PacketWriter}

  setup do
    {account, character} = account_with_character()
    {_, other} = account_with_character()

    state = %{
      session_data: %{account_id: account.id, character_id: character.id, character: character}
    }

    {:ok, account: account, character: character, other: other, state: state}
  end

  defp binding(action_id, code) do
    %{
      input_action_id: action_id,
      device_enum_00: 1,
      device_enum_01: 0,
      device_enum_02: 0,
      code_00: code,
      code_01: 0,
      code_02: 0,
      meta_keys_00: 2,
      meta_keys_01: 0,
      meta_keys_02: 0,
      event_type_00: 1,
      event_type_01: 0,
      event_type_02: 0
    }
  end

  # The client's save: the same bidirectional message the server writes.
  defp save(bindings, character_id, state) do
    {:ok, writer} =
      BiInputKeySet.write(
        %BiInputKeySet{bindings: bindings, character_id: character_id},
        PacketWriter.new()
      )

    InputKeySetHandler.Save.handle(PacketWriter.to_binary(writer), state)
  end

  defp request(character_id, state) do
    payload = <<character_id::little-64>>

    assert {:reply_world_encrypted, :bi_input_key_set, data, ^state} =
             InputKeySetHandler.handle(payload, state)

    assert {:ok, reply, _} = BiInputKeySet.read(PacketReader.new(data))
    reply
  end

  defp select(value, state), do: InputKeySetHandler.Select.handle(<<value::little-32>>, state)

  # The writes go through the character's write-behind queue; a read of the database waits for it,
  # as the login read does (CharacterSelectHandler flushes first).
  defp stored(character_id) do
    WriteBehind.flush(character_id)
    Characters.get_character(character_id)
  end

  test "a saved character set comes back on request, for that character", %{
    character: c,
    state: state
  } do
    bindings = [binding(12, 87), binding(40, 32)]
    assert {:ok, ^state} = save(bindings, c.id, state)

    reply = request(c.id, state)
    assert reply.character_id == c.id
    assert reply.bindings == bindings
  end

  test "the account's set and the character's set are kept apart", %{character: c, state: state} do
    save([binding(5, 65)], 0, state)
    save([binding(6, 66)], c.id, state)

    assert request(0, state).bindings == [binding(5, 65)]
    assert request(c.id, state).bindings == [binding(6, 66)]
  end

  test "a save replaces the whole set; a binding left out is gone", %{character: c, state: state} do
    save([binding(12, 87), binding(40, 32)], c.id, state)
    save([binding(40, 33)], c.id, state)

    assert request(c.id, state).bindings == [binding(40, 33)]

    # An empty save clears the set (the client then uses its defaults).
    save([], c.id, state)
    assert request(c.id, state).bindings == []
  end

  test "the same action twice in one save keeps the later binding", %{character: c, state: state} do
    save([binding(12, 87), binding(12, 88)], c.id, state)
    assert request(c.id, state).bindings == [binding(12, 88)]
  end

  test "nothing stored answers an empty set (the client's defaults)", %{
    character: c,
    state: state
  } do
    assert request(0, state).bindings == []
    assert request(c.id, state).bindings == []
  end

  test "another character's set can be neither written nor read", %{other: other, state: state} do
    assert {:ok, ^state} = save([binding(12, 87)], other.id, state)
    WriteBehind.flush(state.session_data.character_id)
    assert InputKeySets.get({:character, other.id}) == []

    InputKeySets.put({:character, other.id}, [binding(3, 3)])
    assert request(other.id, state) == %BiInputKeySet{bindings: [], character_id: other.id}
  end

  test "a malformed or oversized save is ignored without a crash", %{character: c, state: state} do
    too_many = BiInputKeySet.max_bindings() + 1

    for payload <- [
          <<>>,
          <<1, 2, 3>>,
          # A forged count with no bindings behind it.
          <<too_many::little-32, c.id::little-64>>,
          <<0xFFFFFFFF::little-32>>,
          # One binding announced, cut short.
          <<1::little-32, 0xAB, 0xCD>>,
          :crypto.strong_rand_bytes(64)
        ] do
      assert {:ok, ^state} = InputKeySetHandler.Save.handle(payload, state)
    end

    assert InputKeySets.get({:character, c.id}) == []
    assert InputKeySets.get({:account, state.session_data.account_id}) == []
  end

  test "a short or garbage request is ignored without a crash", %{state: state} do
    for payload <- [<<>>, <<1, 2, 3>>] do
      assert {:ok, ^state} = InputKeySetHandler.handle(payload, state)
    end
  end

  test "the reader refuses a count above the limit before reading a binding" do
    payload = <<BiInputKeySet.max_bindings() + 1::little-32>>
    assert {:error, :too_many_bindings} = BiInputKeySet.read(PacketReader.new(payload))
  end

  test "a request without a character in play answers the account's set only", %{account: a} do
    state = %{session_data: %{account_id: a.id}}
    InputKeySets.put({:account, a.id}, [binding(9, 9)])

    assert request(0, state).bindings == [binding(9, 9)]
    assert request(123, state).bindings == []
  end

  test "ClientSetInputKeySet stores the account or character set; ServerPlayerCreate sends it",
       %{character: c, state: state} do
    assert {:ok, state} = select(4, state)
    assert state.session_data.character.input_key_set == 4

    stored = stored(c.id)
    assert stored.input_key_set == 4
    assert ServerPlayerCreate.from_character(stored).input_key_set == 4

    assert {:ok, _} = select(3, state)
    assert stored(c.id).input_key_set == 3

    # Only the account's (3) and the character's (4) set may be chosen.
    for bad <- [0, 2, 5, 0xFFFFFFFF] do
      assert {:ok, ^state} = select(bad, state)
    end

    assert stored(c.id).input_key_set == 3
    assert {:ok, ^state} = InputKeySetHandler.Select.handle(<<1, 2>>, state)
  end

  test "a new character starts on the client's defaults (0)", %{character: c} do
    assert stored(c.id).input_key_set == 0
    assert ServerPlayerCreate.from_character(c).input_key_set == 0
  end
end
