defmodule BezgelorProtocol.Handler.LogoutHandler do
  @moduledoc """
  ClientLogoutRequest (0x00BF): the player asks to log out (`initiated` 1) or
  cancels (0).

  A request is answered with ServerLogoutUpdate and the time the client counts
  down: none in Thayd (122), Illium (2191) or a residence (1630), 30 seconds
  elsewhere (`config :bezgelor_protocol, :logout_countdown_ms`; a testing server
  may set LOGOUT_COUNTDOWN_SECONDS=0). The client then sends ClientLogoutConfirm
  (`BezgelorProtocol.Handler.LogoutConfirmHandler`), which takes the player out
  of the world no earlier than the countdown's end.

  A cancel is not answered: the client has already cleared its own state, and
  the stock interface answers a "cancelled" reply with another cancel.
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.{PacketReader, PacketWriter, WorldZone}
  alias BezgelorProtocol.Packets.World.ServerLogoutUpdate

  require Logger

  @default_countdown_ms 30_000
  @capitals [122, 2191]
  # The residences' own zone; others below it (expeditions, the casino) wait.
  @residence 1630

  @impl true
  def handle(payload, state) do
    {:ok, initiated, _reader} = PacketReader.read_bits(PacketReader.new(payload), 1)

    if initiated == 1 do
      delay = delay_ms(state.session_data[:zone_id])
      Logger.info("Player logout requested (#{div(delay, 1000)} s)")
      logout = %{due: System.monotonic_time(:millisecond) + delay, token: make_ref()}
      {:ok, writer} = ServerLogoutUpdate.write(%ServerLogoutUpdate{time_till_logout: delay}, PacketWriter.new())

      {:reply_world_encrypted, :server_logout_update, PacketWriter.to_binary(writer),
       put_in(state.session_data[:logout], logout)}
    else
      Logger.debug("Player logout cancelled")
      {:ok, put_in(state.session_data[:logout], nil)}
    end
  end

  @doc "The countdown a logout from `zone_id` waits."
  @spec delay_ms(non_neg_integer() | nil) :: non_neg_integer()
  def delay_ms(@residence), do: 0

  def delay_ms(zone_id) when is_integer(zone_id) and zone_id > 0 do
    if Enum.any?([zone_id | WorldZone.ancestors(zone_id)], &(&1 in @capitals)), do: 0, else: countdown_ms()
  end

  def delay_ms(_zone_id), do: countdown_ms()

  defp countdown_ms, do: Application.get_env(:bezgelor_protocol, :logout_countdown_ms, @default_countdown_ms)
end
