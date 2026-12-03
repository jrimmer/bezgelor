defmodule BezgelorProtocol.ClientOracle.InspectPacketsTest do
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.{ClientOracle, PacketReader}
  alias BezgelorProtocol.Packets.World.{ClientInspectPlayerRequest, ServerInspectPlayerResponse}

  @sword %{guid: 501, item_id: 1_394, location: :equipped, bag_index: 16, durability: 1.0}
  @chest %{guid: 502, item_id: 2_026, location: :equipped, bag_index: 0, durability: 0.5}

  defp check(packet) do
    payload = ClientOracle.encode(ServerInspectPlayerResponse, packet)
    opcode = ServerInspectPlayerResponse.opcode()
    assert :ok = ClientOracle.accepts?(opcode, payload)

    assert {:error, _} =
             ClientOracle.accepts?(opcode, binary_part(payload, 0, byte_size(payload) - 1))
  end

  test "ServerInspectPlayerResponse with two equipped items is accepted by the client parser" do
    check(%ServerInspectPlayerResponse{unit_id: 0x2000_0002, items: [@sword, @chest]})
  end

  test "ServerInspectPlayerResponse with no item" do
    check(%ServerInspectPlayerResponse{unit_id: 0x2000_0002, items: []})
  end

  test "ClientInspectPlayerRequest is the other player's unit id" do
    assert {:ok, %ClientInspectPlayerRequest{unit_id: 0x2000_0002}, _} =
             ClientInspectPlayerRequest.read(PacketReader.new(<<0x2000_0002::little-32>>))
  end
end
