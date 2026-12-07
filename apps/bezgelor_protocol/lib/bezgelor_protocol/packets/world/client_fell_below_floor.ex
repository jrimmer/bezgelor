defmodule BezgelorProtocol.Packets.World.ClientFellBelowFloor do
  @moduledoc """
  ClientFellBelowFloor (0x00FC): the player is under the world's floor. The client finds the
  surface above the top of the player and, when it is more than a metre above it with no way up,
  sends `below` set and the player's position; it sends the flag again once that changes. A
  player under the floor dies (a death's durability loss included). The name is ours.
  """
  @behaviour BezgelorProtocol.Packet.Readable

  alias BezgelorProtocol.PacketReader

  defstruct below: false, position: {0.0, 0.0, 0.0}

  @impl true
  def opcode, do: :client_fell_below_floor

  @impl true
  def read(reader) do
    with {:ok, below, reader} <- PacketReader.read_bits(reader, 1),
         {:ok, x, reader} <- PacketReader.read_float32(reader),
         {:ok, y, reader} <- PacketReader.read_float32(reader),
         {:ok, z, reader} <- PacketReader.read_float32(reader),
         do: {:ok, %__MODULE__{below: below == 1, position: {x, y, z}}, reader}
  end
end
