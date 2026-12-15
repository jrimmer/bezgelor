defmodule BezgelorProtocol.Packets.World.ServerUnitEvaded do
  @moduledoc """
  ServerUnitEvaded (0x0897): a creature gave up the fight and runs home. Sent
  to each player on its threat list; the client fires its UnitEvaded event
  (the "Evade" combat text).

  `unit_id` uint32, `reason` uint32 (4: the creature evaded).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct unit_id: 0, reason: 4

  @impl true
  def opcode, do: :server_unit_evaded

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_uint32(p.unit_id)
     |> PacketWriter.write_uint32(p.reason)}
  end
end
