defmodule BezgelorWorld.Handler.InspectHandler do
  @moduledoc """
  ClientInspectPlayerRequest (0x0552): the player inspects another player, and is answered with
  that player's equipped items (ServerInspectPlayerResponse), as NexusForever's
  `ClientInspectPlayerRequestHandler` does: the items of the Equipped location, the unit id
  echoed. A unit that is no player in the inspector's zone instance gets no answer.

  The zone says which character the unit is (`BezgelorWorld.Zone.Instance.trade_probe/2`, the
  players it holds); the items come from the database (`BezgelorDb.Inventory`).
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.PacketReader

  alias BezgelorProtocol.Packets.World.{
    ClientInspectPlayerRequest,
    NetworkItem,
    ServerInspectPlayerResponse
  }

  alias BezgelorWorld.Handler.InventoryHandler
  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  require Logger

  @impl true
  def handle(payload, state) do
    case ClientInspectPlayerRequest.read(PacketReader.new(payload)) do
      {:ok, %{unit_id: unit_id}, _reader} -> inspect_unit(unit_id, state)
      {:error, reason} -> {:error, reason}
    end
  end

  defp inspect_unit(unit_id, state) do
    session = state.session_data

    with world_id when not is_nil(world_id) <- session[:world_id],
         {:ok, character_id} <- character_of(world_id, session[:instance_id] || 1, unit_id) do
      InventoryHandler.reply([response(unit_id, character_id)], state)
    else
      _ ->
        Logger.debug("[Inspect] unit #{unit_id} is no player here")
        {:ok, state}
    end
  end

  defp character_of(world_id, instance_id, unit_id) do
    case ZoneInstance.trade_probe({world_id, instance_id}, [unit_id]) do
      %{^unit_id => %{character_id: id}} when is_integer(id) -> {:ok, id}
      _ -> :error
    end
  catch
    :exit, _reason -> :error
  end

  @doc "ServerInspectPlayerResponse for unit `unit_id`: the equipped items of `character_id`."
  @spec response(non_neg_integer(), integer()) :: struct()
  def response(unit_id, character_id) do
    items =
      character_id
      |> BezgelorDb.Inventory.get_items(:equipped)
      |> Enum.map(&NetworkItem.from_db/1)

    %ServerInspectPlayerResponse{unit_id: unit_id, items: items}
  end
end
