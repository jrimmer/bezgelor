defmodule BezgelorProtocol.ClientOracle.InputKeySetPacketsTest do
  @moduledoc """
  Keybinding messages against the client itself (bez-wk8o): the client's parser accepts the
  BiInputKeySet the server sends (whole, and rejects it cut short), and the bytes the client's
  own packer produces for ClientSetInputKeySet and ClientRequestInputKeySet read back with our
  readers. The client's message table gives BiInputKeySet (0x056F) both directions,
  ClientRequestInputKeySet (0x0570) an 8-byte struct and ClientSetInputKeySet (0x0571) 4 bytes.
  """
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.{ClientOracle, PacketReader}

  alias BezgelorProtocol.Packets.World.{
    BiInputKeySet,
    ClientRequestInputKeySet,
    ClientSetInputKeySet
  }

  defp binding(action_id, code) do
    %{
      input_action_id: action_id,
      device_enum_00: 1,
      device_enum_01: 2,
      device_enum_02: 0,
      code_00: code,
      code_01: 0,
      code_02: 7,
      meta_keys_00: 4,
      meta_keys_01: 0,
      meta_keys_02: 0,
      event_type_00: 1,
      event_type_01: 3,
      event_type_02: 0
    }
  end

  defp check(packet) do
    payload = ClientOracle.encode(BiInputKeySet, packet)
    assert :ok = ClientOracle.accepts?(:bi_input_key_set, payload)

    assert {:error, _} =
             ClientOracle.accepts?(
               :bi_input_key_set,
               binary_part(payload, 0, byte_size(payload) - 1)
             )

    payload
  end

  test "the client accepts BiInputKeySet with no, one and several bindings" do
    check(%BiInputKeySet{bindings: [], character_id: 0})
    check(%BiInputKeySet{bindings: [binding(12, 87)], character_id: 77})

    payload =
      check(%BiInputKeySet{
        bindings: [binding(12, 87), binding(222, 32), binding(1, 0)],
        character_id: 0
      })

    # And our reader takes back what the client accepted.
    assert {:ok, %BiInputKeySet{bindings: [_, %{input_action_id: 222}, _], character_id: 0}, _} =
             BiInputKeySet.read(PacketReader.new(payload))
  end

  test "ClientSetInputKeySet as the client packs it reads back as the chosen set" do
    for set <- [3, 4] do
      assert {:ok, payload, 32} = ClientOracle.pack(:client_set_input_key_set, <<set::little-32>>)

      assert {:ok, %ClientSetInputKeySet{input_key_set: ^set}, _} =
               ClientSetInputKeySet.read(PacketReader.new(payload))
    end
  end

  test "ClientRequestInputKeySet as the client packs it reads back as the character id" do
    assert {:ok, payload, 64} =
             ClientOracle.pack(:client_request_input_key_set, <<123_456::little-64>>)

    assert {:ok, %ClientRequestInputKeySet{character_id: 123_456}, _} =
             ClientRequestInputKeySet.read(PacketReader.new(payload))
  end
end
