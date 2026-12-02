defmodule BezgelorProtocol.ClientOracle.ThreatListPacketsTest do
  @moduledoc """
  ServerEntityThreatListUpdate (0x0909) against the client's own parser: it takes all 44 bytes,
  puts the unit, the five ids and the five values where its handler reads them (struct +0, +4 and
  +0x18), and refuses a message cut short.
  """
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.ClientOracle
  alias BezgelorProtocol.Packets.World.ServerEntityThreatListUpdate

  @mob 0x4000_0123

  defp words(values), do: for(v <- values, into: <<>>, do: <<v::little-32>>)

  defp check(entries, ids, values) do
    packet = %ServerEntityThreatListUpdate{unit_id: @mob, entries: entries}
    payload = ClientOracle.encode(ServerEntityThreatListUpdate, packet)
    assert byte_size(payload) == 44

    assert :ok = ClientOracle.accepts?(:server_entity_threat_list_update, payload)

    assert {:error, _} =
             ClientOracle.accepts?(:server_entity_threat_list_update, binary_part(payload, 0, 43))

    assert {:ok, %{struct: struct}} =
             ClientOracle.unpack(:server_entity_threat_list_update, payload)

    expected = Base.encode16(words([@mob] ++ ids ++ values), case: :lower)
    assert String.starts_with?(String.downcase(struct), expected)
  end

  test "a full list" do
    check(
      [{11, 500}, {12, 400}, {13, 300}, {14, 200}, {15, 100}],
      [11, 12, 13, 14, 15],
      [500, 400, 300, 200, 100]
    )
  end

  test "two units and the largest value" do
    check(
      [{0x2000_0002, 0xFFFF_FFFF}, {0x2000_0001, 1}],
      [0x2000_0002, 0x2000_0001, 0, 0, 0],
      [0xFFFF_FFFF, 1, 0, 0, 0]
    )
  end

  test "an empty list" do
    check([], [0, 0, 0, 0, 0], [0, 0, 0, 0, 0])
  end
end
