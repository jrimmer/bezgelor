defmodule BezgelorProtocol.ClientOracle.VendorSellJunkPacketsTest do
  @moduledoc """
  ClientSellJunkToVendor (0x0167) against the client itself (bez-o64c): the client's message table
  gives it a 1-byte struct and the pack function it shares with ClientLogoutConfirm
  (0x140001ba0), which writes nothing. The client's own packer, run on the struct, sends no bits,
  and our reader takes that (and any stray bytes) as the message.
  """
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.{ClientOracle, PacketReader}
  alias BezgelorProtocol.Packets.World.ClientSellJunkToVendor

  test "the client's packer sends ClientSellJunkToVendor with no payload, and our reader reads it" do
    assert {:ok, payload, 0} = ClientOracle.pack(:client_sell_junk_to_vendor, <<0>>)

    assert {:ok, %ClientSellJunkToVendor{}, _} =
             ClientSellJunkToVendor.read(PacketReader.new(payload))
  end

  test "stray bytes are read as the same empty message" do
    for bytes <- [<<>>, <<1>>, :crypto.strong_rand_bytes(32)] do
      assert {:ok, %ClientSellJunkToVendor{}, _} =
               ClientSellJunkToVendor.read(PacketReader.new(bytes))
    end
  end
end
