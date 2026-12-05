defmodule BezgelorProtocol.Packets.World.ServerUnitFlags do
  @moduledoc """
  ServerUnitFlags (0x0889): a unit's flags, sent right after its
  ServerEntityCreate (`BezgelorData.UnitFlags`).

  `unit_id` uint32, `flags` uint32 (Creature2 flags with the bits the server
  adds), `ui_flags` uint32 (Creature2 UI flags; a change of bit 0x100 sets or clears the
  client's corpse state, handler 0x1403dede0).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct unit_id: 0, flags: 0, ui_flags: 0

  @impl true
  def opcode, do: :server_unit_flags

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_uint32(p.unit_id)
     |> PacketWriter.write_uint32(p.flags)
     |> PacketWriter.write_uint32(p.ui_flags)}
  end
end
