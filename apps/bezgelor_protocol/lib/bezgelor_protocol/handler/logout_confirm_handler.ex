defmodule BezgelorProtocol.Handler.LogoutConfirmHandler do
  @moduledoc """
  ClientLogoutConfirm (0x00C0, no payload): the client's logout countdown
  (ServerLogoutUpdate) ran out. The player leaves the world
  (`Connection.leave_world/1`) and is told with ServerLogout (`requested` 1,
  reason 0); the client returns to character select. Without a logout request
  pending, nothing happens.
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.{Connection, PacketWriter}

  require Logger

  @impl true
  def handle(_payload, state) do
    if state.session_data[:logout_requested] do
      Logger.info("Player logout confirmed")
      state = put_in(state.session_data[:logout_requested], false)

      payload =
        PacketWriter.new()
        |> PacketWriter.write_bits(1, 1)
        |> PacketWriter.write_bits(0, 5)
        |> PacketWriter.flush_bits()
        |> PacketWriter.to_binary()

      {:reply_world_encrypted, :server_logout, payload, Connection.leave_world(state)}
    else
      {:ok, state}
    end
  end
end
