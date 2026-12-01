defmodule BezgelorWorld.Handler.InventoryHandler do
  @moduledoc """
  Shared runner for the item message handlers (NexusForever
  `WorldServer/Network/Message/Handler/Item`): load the character's
  inventory, apply one `BezgelorWorld.Inventory` operation, persist it, send
  the resulting packets, and refresh the zone's view of the player when the
  equipment changed (properties, default attack, visuals).

  Handlers aren't told their opcode, so each message has its own module:
  `ItemMoveHandler` (ClientItemMove), `ItemSplitHandler` (ClientItemSplit),
  `ItemDeleteHandler` (ClientItemDelete).
  """

  alias BezgelorProtocol.PacketWriter
  alias BezgelorWorld.Inventory
  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  require Logger

  @doc """
  Run `operation` for the session's character. It gets the inventory model
  (and, when it takes two arguments, the character's money by CurrencyType id)
  and returns `{:ok, model}`, `{:ok, model, currency_deltas, after_packets}`,
  `{:error, %ServerItemError{}}` or `{:ignore, reason}`. Currency and
  inventory changes are saved in one transaction; the reply is the currency
  updates (ServerCombatReward), the inventory packets, then `after_packets`.
  `on_commit`, when given, is called once the change is saved (a vendor purchase tells the zone).
  """
  @spec run(map(), String.t(), function(), [struct()], (-> any()) | nil) :: {:ok, map()} | tuple()
  def run(state, label, operation, before \\ [], on_commit \\ nil) do
    session = state.session_data

    case session[:character_id] do
      nil ->
        {:ok, state}

      character_id ->
        # Vendor operations update the connection's vendor session; put it
        # back if the change can't be saved.
        vendor_session = BezgelorWorld.Vendor.session()

        result =
          try do
            model = Inventory.load(character_id)

            if is_function(operation, 2),
              do: operation.(model, BezgelorDb.Inventory.money(character_id)),
              else: operation.(model)
          rescue
            # NexusForever logs the exception and leaves the inventory as is.
            error -> {:ignore, Exception.message(error)}
          end

        result =
          case result do
            {:ok, model} -> {:ok, model, [], []}
            other -> other
          end

        case result do
          {:ok, model, deltas, after_packets} ->
            case commit(character_id, model, deltas, economy_reasons(label)) do
              {:ok, packets} ->
                if Inventory.equipment_changed?(model), do: refresh_equipment(session)
                quest_items_changed(session)
                if on_commit, do: on_commit.()
                reply(before ++ packets ++ after_packets, state)

              {:error, reason} ->
                Logger.warning("[Inventory] #{label} failed to save: #{inspect(reason)}")
                BezgelorWorld.Vendor.restore_session(vendor_session)
                reply(before, state)
            end

          # a refusal is any packet struct: a ServerItemError, or a guild result for a repair a guild won't pay
          {:error, %{__struct__: _} = error} ->
            reply(before ++ [error], state)

          # or several, answered in order (an item use refused with a generic error and a cast result)
          {:error, [%{__struct__: _} | _] = errors} ->
            reply(before ++ errors, state)

          {:ignore, reason} ->
            Logger.warning("[Inventory] #{label} ignored: #{inspect(reason)}")
            reply(before, state)
        end
    end
  end

  # CollectItem quest objectives count what's in the bags.
  defp quest_items_changed(session) do
    with world_id when not is_nil(world_id) <- session[:world_id],
         guid when not is_nil(guid) <- session[:entity_guid] do
      BezgelorWorld.Zone.Instance.items_changed(
        {world_id, session[:instance_id] || 1},
        guid,
        :all
      )
    end
  end

  # The event stream's source/sink of the item and currency changes of each message.
  defp economy_reasons("ClientVendorPurchase"), do: {:vendor, :vendor_buy}
  defp economy_reasons("ClientSellItemToVendor"), do: {:vendor, :vendor_sell}
  defp economy_reasons("ClientSellJunkToVendor"), do: {:vendor, :vendor_sell}
  defp economy_reasons("ClientBuybackItemFromVendor"), do: {:vendor_buyback, :vendor_buyback}
  defp economy_reasons("ClientItemDelete"), do: {:destroy, :destroy}
  defp economy_reasons("ClientRepairItems"), do: {:repair, :repair}
  defp economy_reasons(_label), do: {nil, :unknown}

  # A delta `{:guild, ctx, guild_id, price}` is a repair paid from a guild's
  # credits (BezgelorWorld.Guild.Bank): paid in the same transaction as the
  # repair, which fails with it.
  defp commit(_character_id, model, [], {item_reason, _}),
    do: Inventory.commit(model, item_opts(item_reason))

  defp commit(character_id, model, deltas, {item_reason, currency_reason}) do
    {guild_payments, deltas} = Enum.split_with(deltas, &match?({:guild, _, _, _}, &1))

    BezgelorDb.WriteBehind.transaction(character_id, fn ->
      for {:guild, ctx, guild_id, price} <- guild_payments do
        case BezgelorWorld.Guild.Bank.pay_repair(ctx, guild_id, price) do
          :ok -> :ok
          {:error, reason} -> BezgelorDb.Repo.rollback({:guild_repair, reason})
        end
      end

      rewards = BezgelorWorld.Vendor.apply_currency(character_id, deltas, currency_reason)

      case Inventory.commit(model, item_opts(item_reason)) do
        {:ok, packets} -> rewards ++ packets
        {:error, reason} -> BezgelorDb.Repo.rollback(reason)
      end
    end)
  rescue
    error -> {:error, Exception.message(error)}
  end

  defp item_opts(nil), do: []
  defp item_opts(reason), do: [reason: reason]

  @doc "Reply with packet structs, world-encrypted, in order."
  def reply([], state), do: {:ok, state}

  def reply(packets, state) do
    encoded =
      Enum.map(packets, fn packet ->
        module = packet.__struct__
        {:ok, writer} = module.write(packet, PacketWriter.new())
        {module.opcode(), PacketWriter.to_binary(writer)}
      end)

    {:reply_multi_world_encrypted, encoded, state}
  end

  defp refresh_equipment(session) do
    with world_id when not is_nil(world_id) <- session[:world_id],
         guid when not is_nil(guid) <- session[:entity_guid] do
      ZoneInstance.refresh_equipment({world_id, session[:instance_id] || 1}, guid)
    end
  end
end
