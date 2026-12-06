defmodule BezgelorWorld.Handler.FallingDamageHandler do
  @moduledoc "ClientFallingDamage: the zone takes the share of health the client sent (`Zone.Instance.falling_damage/3`)."
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.PacketReader
  alias BezgelorProtocol.Packets.World.ClientFallingDamage
  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  @impl true
  def handle(payload, state) do
    session = state.session_data

    with {:ok, %ClientFallingDamage{fraction: fraction}, _} <- ClientFallingDamage.read(PacketReader.new(payload)),
         world_id when not is_nil(world_id) <- session[:world_id],
         guid when not is_nil(guid) <- session[:entity_guid] do
      ZoneInstance.falling_damage({world_id, session[:instance_id] || 1}, guid, fraction)
    end

    {:ok, state}
  end
end
