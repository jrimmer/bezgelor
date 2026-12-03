defmodule BezgelorProtocol.Handler.KnockdownBreakHandler do
  @moduledoc """
  Handles ClientCCStateKnockdownBreak (0x015C): a knocked-down player pressed a
  direction to get up. Layout: the direction, one byte (1 forward, 2 back,
  3 left, 4 right). The zone removes the knockdown and casts the dive that way
  (`BezgelorWorld.Zone.Mobility`).
  """

  @behaviour BezgelorProtocol.Handler
  @compile {:no_warn_undefined, [BezgelorWorld.Zone.Instance]}

  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  @impl true
  def handle(payload, state) do
    session = state.session_data

    with {:ok, direction, _reader} <- PacketReader.read_bits(PacketReader.new(payload), 8),
         world_id when not is_nil(world_id) <- session[:world_id],
         guid when not is_nil(guid) <- session[:entity_guid] do
      ZoneInstance.mobility({world_id, session[:instance_id] || 1}, guid, {:knockdown_break, direction})
      {:ok, BezgelorProtocol.MovementCheck.dashed(state)}
    else
      _ -> {:ok, state}
    end
  end
end
