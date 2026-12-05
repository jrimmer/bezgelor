defmodule BezgelorProtocol.Packets.World.ServerLogoutUpdate do
  @moduledoc """
  ServerLogoutUpdate (0x0092): the answer to a logout request
  (ClientLogoutRequest). The client counts `time_till_logout` down, then sends
  ClientLogoutConfirm.

  `time_till_logout` uint32 (ms), then the rest of the message, zero: a 1-bit
  "cancelled" flag and the exit window's earnings (experience, elder points and
  currencies), 2,273 bits in all.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  @bits 2273

  defstruct time_till_logout: 0

  @impl true
  def opcode, do: :server_logout_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    writer = PacketWriter.write_uint32_bits(writer, p.time_till_logout)
    {:ok, Enum.reduce(1..(@bits - 32), writer, fn _, w -> PacketWriter.write_bits(w, 0, 1) end)}
  end
end
