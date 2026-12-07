defmodule BezgelorWorld.Quest.MemoryStore do
  @moduledoc """
  In-memory `BezgelorWorld.Quest.Store` (an ETS table), for tests and running
  without a database. `dump/1` returns what was stored for a character.
  """
  @behaviour BezgelorWorld.Quest.Store

  @table __MODULE__

  @impl true
  def load(character_id) do
    character_id |> dump() |> Map.get(:quests, %{}) |> Map.values()
  end

  @impl true
  def save_quest(character_id, quest),
    do: update(character_id, &put_in(&1, [:quests, quest.id], quest))

  @impl true
  def delete_quest(character_id, quest_id),
    do: update(character_id, &update_in(&1, [:quests], fn q -> Map.delete(q, quest_id) end))

  @impl true
  def complete_quest(character_id, quest), do: save_quest(character_id, quest)

  @impl true
  def forget_quests(character_id, quest_ids),
    do: update(character_id, &update_in(&1, [:quests], fn q -> Map.drop(q, quest_ids) end))

  @impl true
  def save_experience(character_id, total_xp, level, rest_bonus_xp),
    do:
      update(
        character_id,
        &Map.merge(&1, %{total_xp: total_xp, level: level, rest_bonus_xp: rest_bonus_xp})
      )

  @impl true
  def save_elder_points(character_id, gauge, total),
    do: update(character_id, &Map.merge(&1, %{elder_points: gauge, elder_points_total: total}))

  @impl true
  def add_currency(character_id, currency_type, amount) do
    update(
      character_id,
      &update_in(&1, [:currency, currency_type], fn v -> (v || 0) + amount end)
    )

    {:ok, get_in(dump(character_id), [:currency, currency_type])}
  end

  # Account balances are kept per account under {:account, id} (no packets from the
  # account layer here: the grant packet is built directly).
  @impl true
  def add_account_currency(account_id, currency_id, amount, _details) do
    key = {:account, account_id}
    update(key, &update_in(&1, [:currency, currency_id], fn v -> (v || 0) + amount end))
    balance = get_in(dump(key), [:currency, currency_id])

    {:ok, balance,
     [%BezgelorProtocol.Packets.World.ServerAccountCurrencyGrant{type: currency_id, new_amount: balance}]}
  end

  @doc "Everything stored for a character."
  def dump(character_id) do
    ensure_table()

    case :ets.lookup(@table, character_id) do
      [{_, data}] -> data
      [] -> %{quests: %{}, currency: %{}}
    end
  end

  @doc "Forget a character."
  def reset(character_id) do
    ensure_table()
    :ets.delete(@table, character_id)
    :ok
  end

  defp update(character_id, fun) do
    data = fun.(dump(character_id))
    :ets.insert(@table, {character_id, data})
    :ok
  end

  defp ensure_table do
    if :ets.whereis(@table) == :undefined do
      # Owned by a process of its own so it outlives the caller.
      caller = self()

      spawn(fn ->
        try do
          :ets.new(@table, [:named_table, :public, :set])
        rescue
          ArgumentError -> :already_created
        end

        send(caller, {@table, :ready})
        Process.sleep(:infinity)
      end)

      receive do
        {@table, :ready} -> :ok
      after
        1_000 -> :ok
      end
    end

    :ok
  end
end
