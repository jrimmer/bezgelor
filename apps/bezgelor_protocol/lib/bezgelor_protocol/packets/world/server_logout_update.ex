defmodule BezgelorProtocol.Packets.World.ServerLogoutUpdate do
  @moduledoc """
  ServerLogoutUpdate (0x0092): the answer to a logout request
  (ClientLogoutRequest). The client counts `time_till_logout` down, then sends
  ClientLogoutConfirm; `cancelled` 1 acknowledges a cancelled logout.

  `time_till_logout` uint32 (ms), `cancelled` uint32, then the rest of the
  message, zero (285 bytes in all; the client reads 2,273 bits).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  @bits 2273

  defstruct time_till_logout: 0, cancelled: false

  @impl true
  def opcode, do: :server_logout_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    writer =
      writer
      |> PacketWriter.write_uint32_bits(p.time_till_logout)
      |> PacketWriter.write_uint32_bits(if(p.cancelled, do: 1, else: 0))

    {:ok, Enum.reduce(1..(@bits - 64), writer, fn _, w -> PacketWriter.write_bits(w, 0, 1) end)}
  end
end
