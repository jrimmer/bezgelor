defmodule BezgelorProtocol.Packets.World.ServerItemModified do
  @moduledoc """
  ServerItemModified (0x007E): the characters an item may still be traded to,
  and for how long (`BezgelorWorld.Trade.GroupWindow`). The client fires its
  ItemModified event and Item:IsTradeableTo answers yes for those characters
  until the time runs out; an empty list closes the window.

  `item_guid` uint64, `count` uint32, `count` x (`realm_id` 14 bits,
  `character_id` uint64), `ms` uint32, bit-packed.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct item_guid: 0, characters: [], ms: 0

  @impl true
  def opcode, do: :server_item_modified

  @impl true
  def write(%__MODULE__{} = p, writer) do
    writer =
      writer
      |> PacketWriter.write_uint64_bits(p.item_guid)
      |> PacketWriter.write_uint32_bits(length(p.characters))

    writer =
      Enum.reduce(p.characters, writer, fn {realm_id, character_id}, w ->
        w
        |> PacketWriter.write_bits(realm_id, 14)
        |> PacketWriter.write_uint64_bits(character_id)
      end)

    {:ok, PacketWriter.write_uint32_bits(writer, p.ms)}
  end
end
