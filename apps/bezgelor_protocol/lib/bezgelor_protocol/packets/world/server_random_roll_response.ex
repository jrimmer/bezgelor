defmodule BezgelorProtocol.Packets.World.ServerRandomRollResponse do
  @moduledoc """
  ServerRandomRollResponse (0x071C): a player's `/roll`. The roller's identity
  (realm id 14 bits, character id 64 bits), then `min`, `max` and `result`
  (uint32 each). The client writes the line in the chat from them.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.AccountIdentity

  defstruct realm_id: 0, character_id: 0, min: 1, max: 100, result: 1

  @impl true
  def opcode, do: :server_random_roll_response

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> AccountIdentity.write(p.realm_id, p.character_id)
     |> PacketWriter.write_uint32_bits(p.min)
     |> PacketWriter.write_uint32_bits(p.max)
     |> PacketWriter.write_uint32_bits(p.result)}
  end
end
