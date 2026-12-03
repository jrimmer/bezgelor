defmodule BezgelorProtocol.Packets.World.ServerHazardAction do
  @moduledoc """
  ServerHazardAction (0x0109): what happened to hazard `id` (14 bits), action 3 bits: 0 enabled
  (Lua `HazardEnabled`), 1 removed (`HazardRemoved`), 2 updated (`HazardUpdated`), 3 clear all.
  Enabled and updated follow the `ServerHazardList` carrying the meter.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct id: 0, action: 2

  @actions %{enabled: 0, removed: 1, updated: 2, clear: 3}

  @impl true
  def opcode, do: :server_hazard_action

  @impl true
  def write(%__MODULE__{id: id, action: action}, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(id, 14)
     |> PacketWriter.write_bits(Map.get(@actions, action, action), 3)}
  end
end
