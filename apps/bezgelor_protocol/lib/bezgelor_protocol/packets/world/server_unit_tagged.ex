defmodule BezgelorProtocol.Packets.World.ServerUnitTagged do
  @moduledoc """
  ServerUnitTagged (0x0879): a creature was tagged by the first player to hit
  it. Sent once per creature to whoever sees it, before ServerUnitTagOwner.

  `unit_id` uint32, `tagger_id` uint32.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct unit_id: 0, tagger_id: 0

  @impl true
  def opcode, do: :server_unit_tagged

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_uint32(p.unit_id)
     |> PacketWriter.write_uint32(p.tagger_id)}
  end
end
