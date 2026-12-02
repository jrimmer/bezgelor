defmodule BezgelorProtocol.Packets.World.ServerEntityThreatListUpdateTest do
  use ExUnit.Case, async: true

  @moduletag :no_client_data

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.ServerEntityThreatListUpdate

  defp bytes(packet) do
    {:ok, writer} = ServerEntityThreatListUpdate.write(packet, PacketWriter.new())
    PacketWriter.to_binary(writer)
  end

  defp words(values), do: for(v <- values, into: <<>>, do: <<v::little-32>>)

  test "the unit, five ids, then their five values; unused places are 0" do
    packet = %ServerEntityThreatListUpdate{
      unit_id: 0x4000_0123,
      entries: [{0x2000_0002, 900}, {0x2000_0001, 100}]
    }

    assert bytes(packet) ==
             words([0x4000_0123, 0x2000_0002, 0x2000_0001, 0, 0, 0, 900, 100, 0, 0, 0])
  end

  test "an empty list is eleven words with only the unit set" do
    assert bytes(%ServerEntityThreatListUpdate{unit_id: 7}) == words([7 | List.duplicate(0, 10)])
  end

  test "only the first five entries are written, and values are held to a uint32" do
    entries = [{1, 0x1_0000_0005}, {2, 50}, {3, 40}, {4, 30}, {5, -1}, {6, 10}]

    assert bytes(%ServerEntityThreatListUpdate{unit_id: 9, entries: entries}) ==
             words([9, 1, 2, 3, 4, 5, 0xFFFF_FFFF, 50, 40, 30, 0])
  end
end
