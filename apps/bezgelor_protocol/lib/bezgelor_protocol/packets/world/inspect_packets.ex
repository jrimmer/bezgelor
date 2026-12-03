defmodule BezgelorProtocol.Packets.World.ClientInspectPlayerRequest do
  @moduledoc """
  ClientInspectPlayerRequest (0x0552): the player asked to inspect another player. One uint32,
  the other player's `UnitId` (client pack function WildStar64 0x14007d010; NexusForever
  `ClientInspectPlayerRequest`).
  """
  @behaviour BezgelorProtocol.Packet.Readable

  alias BezgelorProtocol.PacketReader

  defstruct unit_id: 0

  @impl true
  def opcode, do: :client_inspect_player_request

  @impl true
  def read(reader) do
    with {:ok, unit_id, reader} <- PacketReader.read_bits(reader, 32) do
      {:ok, %__MODULE__{unit_id: unit_id}, reader}
    end
  end
end

defmodule BezgelorProtocol.Packets.World.ServerInspectPlayerResponse do
  @moduledoc """
  ServerInspectPlayerResponse (0x0553): the inspected player's equipped items. UnitId uint32,
  then a 5-bit count and that many `Item`s (`BezgelorProtocol.Packets.World.NetworkItem`; client
  unpack WildStar64 0x14008f8d0, NexusForever `ServerInspectPlayerResponse`).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.NetworkItem

  # The count is 5 bits.
  @max_items 31

  defstruct unit_id: 0, items: []

  @impl true
  def opcode, do: :server_inspect_player_response

  @impl true
  def write(%__MODULE__{unit_id: unit_id, items: items}, writer) do
    items = Enum.take(items, @max_items)

    writer =
      writer
      |> PacketWriter.write_uint32(unit_id)
      |> PacketWriter.write_bits(length(items), 5)

    {:ok, Enum.reduce(items, writer, &NetworkItem.write_item(&2, &1))}
  end
end
