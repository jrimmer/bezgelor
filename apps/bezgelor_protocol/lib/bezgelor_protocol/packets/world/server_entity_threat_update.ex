defmodule BezgelorProtocol.Packets.World.ServerEntityThreatUpdate do
  @moduledoc """
  ServerEntityThreatUpdate (0x090A): a unit's target changed. Sent with
  ServerEntityTargetUnit; the client fires TargetedByUnit for the new target
  and UnTargetedByUnit for the old one (target 0: no target).

  `unit_id` uint32, `target_id` uint32, `unknown` uint32 (0).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct unit_id: 0, target_id: 0, unknown: 0

  @impl true
  def opcode, do: :server_entity_threat_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_uint32(p.unit_id)
     |> PacketWriter.write_uint32(p.target_id)
     |> PacketWriter.write_uint32(p.unknown)}
  end
end
