defmodule BezgelorProtocol.Packets.World.ServerPvpRatingUpdate do
  @moduledoc """
  ServerPvpRatingUpdate (0x0140): the player's personal PvP ratings. A uint32 count, then per
  entry:

      season 8 | rating type 3 | rating u32 | wins u32 | losses u32 | draws u32

  Rating types: 0 2v2, 1 3v3, 2 5v5, 3 battleground, 4 warplot. The client keeps them by season
  and type; prerequisites 251-255 read the rating of types 0-4.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct ratings: []

  @impl true
  def opcode, do: :server_pvp_rating_update

  @impl true
  def write(%__MODULE__{ratings: ratings}, writer) do
    {:ok,
     Enum.reduce(ratings, PacketWriter.write_bits(writer, length(ratings), 32), fn r, w ->
       w
       |> PacketWriter.write_bits(r.season, 8)
       |> PacketWriter.write_bits(r.rating_type, 3)
       |> PacketWriter.write_bits(r.rating, 32)
       |> PacketWriter.write_bits(r.wins, 32)
       |> PacketWriter.write_bits(r.losses, 32)
       |> PacketWriter.write_bits(r.draws, 32)
     end)}
  end
end
