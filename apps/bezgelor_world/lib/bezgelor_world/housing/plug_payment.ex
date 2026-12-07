defmodule BezgelorWorld.Housing.PlugPayment do
  @moduledoc """
  Paying for a plug (placement or repair) in one transaction with the write it
  buys: credits and renown from the character's currency row, items from the
  bags first and the supply satchel second (tradeskill materials live there),
  War Coins (a Warplot plug) from the war party that owns the Warplot,
  and the plot write itself. Any failure rolls the whole thing back.

  `charge/3` takes what `Housing.Plugs.charges/2` computed. It returns the
  packets to send (currency totals, item changes, satchel updates) and emits
  the economy events (`currency.changed` with the sink `:housing`,
  `item.removed` with the sink `:housing`) after the commit.
  """

  alias BezgelorDb.Repo
  alias BezgelorDb.Tradeskills, as: TradeskillsDb
  alias BezgelorData.Tradeskills, as: Data
  alias BezgelorWorld.Crafting.Materials
  alias BezgelorWorld.{EconomyEvents, Inventory, SupplySatchel, Vendor}

  require Logger

  @type charges :: %{money: %{pos_integer() => non_neg_integer()}, items: %{non_neg_integer() => pos_integer()}}

  @doc """
  Take `charges` from `character_id` and run `write` (a function returning
  `:ok`, `{:ok, value}` or `{:error, reason}`) in one transaction:
  `{:ok, value, packets}`, `{:error, :cannot_afford}` or `{:error, reason}`
  from the write.
  """
  @spec charge(integer(), charges(), (-> :ok | {:ok, term()} | {:error, term()}), integer() | nil) ::
          {:ok, term(), [struct()]} | {:error, term()}
  def charge(character_id, %{money: money, items: items} = charges, write, war_party \\ nil) do
    war_coins = Map.get(charges, :war_coins, 0)

    result =
      BezgelorDb.WriteBehind.transaction(character_id, fn ->
        if money != %{} or items != %{}, do: TradeskillsDb.lock_character!(character_id)

        with :ok <- enough_money(character_id, money),
             :ok <- take_war_coins(war_party, war_coins),
             {:ok, item_packets, deltas} <- take_items(character_id, items) do
          currency_packets =
            Vendor.apply_currency(
              character_id,
              Enum.map(money, fn {type, amount} -> {type, -amount} end),
              :housing
            )

          case write.() do
            {:ok, value} -> {value, currency_packets ++ item_packets, deltas}
            :ok -> {:ok, currency_packets ++ item_packets, deltas}
            {:error, reason} -> Repo.rollback(reason)
          end
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)

    case result do
      {:ok, {value, packets, deltas}} ->
        EconomyEvents.items(character_id, deltas, :housing)
        if war_coins > 0, do: BezgelorWorld.Guild.Manager.war_coins_changed(war_party, -war_coins)
        {:ok, if(value == :ok, do: :ok, else: value), packets}

      {:error, reason} ->
        {:error, reason}
    end
  rescue
    error ->
      Logger.warning("[Housing] plug payment failed: #{Exception.message(error)}")
      {:error, :failed}
  end

  # A Warplot plug's War Coins, from the war party that owns the Warplot (the residence's guild owner).
  defp take_war_coins(_gid, 0), do: :ok
  defp take_war_coins(nil, _n), do: {:error, :cannot_afford}

  defp take_war_coins(gid, n) do
    case BezgelorDb.Guilds.adjust_war_coins(gid, -n) do
      {:ok, _left} -> :ok
      {:error, :insufficient} -> {:error, :cannot_afford}
    end
  end

  defp enough_money(_cid, money) when map_size(money) == 0, do: :ok

  defp enough_money(cid, money) do
    have = BezgelorDb.Inventory.money(cid)

    if Enum.all?(money, fn {type, amount} -> Map.get(have, type, 0) >= amount end),
      do: :ok,
      else: {:error, :cannot_afford}
  end

  defp take_items(_cid, items) when map_size(items) == 0, do: {:ok, [], []}

  defp take_items(cid, items) do
    model = Inventory.load(cid)
    satchel = SupplySatchel.load(cid)
    needs = Enum.sort(Map.to_list(items))
    bags = Map.new(needs, fn {item, _} -> {item, Inventory.item_count(model, item)} end)

    with {:ok, plan} <- plan(needs, bags, satchel),
         {:ok, satchel2} <- take_satchel(satchel, plan.satchel),
         model = Enum.reduce(plan.bags, model, fn {item, n}, m -> Inventory.remove_count(m, item, n, :player_requested) end),
         {:ok, packets} <- Inventory.commit(model, emit: false) do
      satchel_deltas = for {material, n} <- plan.satchel, do: {material_item(material), -n}
      deltas = Inventory.item_deltas(model) ++ satchel_deltas
      {:ok, packets ++ SupplySatchel.save(cid, satchel, satchel2), merge(deltas)}
    else
      {:error, {:missing, _item, _short}} -> {:error, :cannot_afford}
      {:error, reason} -> {:error, reason}
    end
  end

  defp plan(needs, bags, satchel), do: Materials.plan(needs, bags, satchel, &SupplySatchel.material_id/1)

  defp take_satchel(satchel, takes) do
    Enum.reduce_while(takes, {:ok, satchel}, fn {material, n}, {:ok, s} ->
      case SupplySatchel.take(s, material, n) do
        {:ok, s} -> {:cont, {:ok, s}}
        _ -> {:halt, {:error, :cannot_afford}}
      end
    end)
  end

  defp material_item(material_id) do
    case Data.material(material_id) do
      %{item2IdStatRevolution: item} -> item
      _ -> 0
    end
  end

  defp merge(deltas) do
    deltas
    |> Enum.reduce(%{}, fn {item, n}, acc -> Map.update(acc, item, n, &(&1 + n)) end)
    |> Enum.reject(fn {_, n} -> n == 0 end)
  end
end
