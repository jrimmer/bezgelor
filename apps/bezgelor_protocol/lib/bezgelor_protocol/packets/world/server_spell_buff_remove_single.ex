defmodule BezgelorProtocol.Packets.World.ServerSpellBuffRemoveSingle do
  @moduledoc """
  ServerSpellBuffRemoveSingle (0x0813): a cast's lasting effects ran out on
  one unit (the buff's time is up).

  `server_unique_id` uint32 (the cast), `target_id` uint32.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct server_unique_id: 0, target_id: 0

  @impl true
  def opcode, do: :server_spell_buff_remove_single

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_uint32(p.server_unique_id)
     |> PacketWriter.write_uint32(p.target_id)}
  end
end
