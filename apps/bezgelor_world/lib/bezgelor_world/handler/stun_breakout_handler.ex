defmodule BezgelorWorld.Handler.StunBreakoutHandler do
  @moduledoc """
  ClientCCStateStunUpdate (0x00C3, 2 bytes): a stunned player's direction keys
  changed; the second byte holds the keys pressed (a bit per direction). The
  zone counts them toward the breakout (`Zone.PlayerAuras.stun_keys/4`).
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  @impl true
  def handle(<<_flag, keys, _::binary>>, state) do
    session = state.session_data

    with world_id when is_integer(world_id) <- session[:world_id],
         guid when is_integer(guid) <- session[:entity_guid] do
      ZoneInstance.stun_keys({world_id, session[:instance_id] || 1}, guid, keys)
    end

    {:ok, state}
  end

  def handle(_payload, state), do: {:ok, state}
end
