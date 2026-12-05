defmodule BezgelorProtocol.Handler.KnockdownBreakHandler do
  @moduledoc """
  Handles ClientCCStateKnockdownBreak (0x015C): a knocked-down player pressed a
  direction to get up.

  Layout: DashDirection, 3 bits (1 forward, 2 back, 3 left, 4 right), as
  ClientDash (WildStar64.exe 0x14007edf0). The zone decides and casts the dive
  that way (`BezgelorWorld.Zone.Mobility`). As with a dash, the movement check
  allows the distance only once the zone's cast has started
  (`{:dash_granted}`), never on the packet alone.
  """

  @behaviour BezgelorProtocol.Handler
  @compile {:no_warn_undefined, [BezgelorWorld.Zone.Instance]}

  alias BezgelorProtocol.Handler.DashHandler
  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  require Logger

  @impl true
  def handle(payload, state) do
    session = state.session_data

    with {:ok, direction} <- DashHandler.read(payload),
         world_id when not is_nil(world_id) <- session[:world_id],
         guid when not is_nil(guid) <- session[:entity_guid] do
      ZoneInstance.mobility({world_id, session[:instance_id] || 1}, guid, {:knockdown_break, direction})
      {:ok, state}
    else
      {:error, reason} ->
        Logger.warning("[Mobility] Failed to parse ClientCCStateKnockdownBreak: #{inspect(reason)}")
        {:ok, state}

      _ ->
        {:ok, state}
    end
  end
end
