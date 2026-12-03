defmodule BezgelorProtocol.Handler.LogoutHandler do
  @moduledoc """
  ClientLogoutRequest (0x00BF): the player asks to log out (`initiated` 1) or
  cancels (0).

  A request is answered with ServerLogoutUpdate and the time the client counts
  down: none in a capital or a residence (a zone under Thayd 122, Illium 2191
  or Housing 1630), 30 seconds elsewhere. The client then sends
  ClientLogoutConfirm (`BezgelorProtocol.Handler.LogoutConfirmHandler`), which
  takes the player out of the world. A cancel is acknowledged
  (`cancelled` 1).
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.{PacketReader, PacketWriter}
  alias BezgelorProtocol.Packets.World.ServerLogoutUpdate

  require Logger

  @countdown_ms 30_000
  @instant_zones [122, 2191, 1630]

  @impl true
  def handle(payload, state) do
    {:ok, initiated, _reader} = PacketReader.read_bits(PacketReader.new(payload), 1)

    if initiated == 1 do
      delay = if instant?(state.session_data[:zone_id]), do: 0, else: @countdown_ms
      Logger.info("Player logout requested (#{div(delay, 1000)} s)")
      state = put_in(state.session_data[:logout_requested], true)
      reply(%ServerLogoutUpdate{time_till_logout: delay}, state)
    else
      Logger.debug("Player logout cancelled")
      state = put_in(state.session_data[:logout_requested], false)
      reply(%ServerLogoutUpdate{cancelled: true}, state)
    end
  end

  defp reply(packet, state) do
    {:ok, writer} = ServerLogoutUpdate.write(packet, PacketWriter.new())
    {:reply_world_encrypted, :server_logout_update, PacketWriter.to_binary(writer), state}
  end

  # Is the zone, or a zone it is part of, a capital or the housing zone?
  defp instant?(zone_id), do: instant?(zone_id, 0)

  defp instant?(zone_id, depth) when is_integer(zone_id) and zone_id > 0 and depth < 10 do
    zone_id in @instant_zones or
      case BezgelorData.Store.get(:zones, zone_id) do
        {:ok, %{parent_zone_id: parent}} -> instant?(parent, depth + 1)
        _ -> false
      end
  end

  defp instant?(_zone_id, _depth), do: false
end
