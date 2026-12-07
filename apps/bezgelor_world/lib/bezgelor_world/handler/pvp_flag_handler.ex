defmodule BezgelorWorld.Handler.PvpFlagHandler do
  @moduledoc """
  ClientPvpToggleFlags: the player turns its PvP flag on or off; its zone instance keeps the
  flags and tells everyone there (ServerUnitPvpStateChange).
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.Packets.World.ClientPvpToggleFlags
  alias BezgelorWorld.Zone.Instance

  require Logger

  @impl true
  def handle(payload, state) do
    with {:ok, %{enable: enable?}} <- ClientPvpToggleFlags.read(payload),
         world_id when not is_nil(world_id) <- state.session_data[:world_id],
         guid when not is_nil(guid) <- state.session_data[:entity_guid] do
      Instance.set_pvp_flag({world_id, state.session_data[:instance_id] || 1}, guid, enable?)
    else
      {:error, reason} -> Logger.warning("[PvP] Could not parse ClientPvpToggleFlags: #{inspect(reason)}")
      _ -> :ok
    end

    {:ok, state}
  end
end
