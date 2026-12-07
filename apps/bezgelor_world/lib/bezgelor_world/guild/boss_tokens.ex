defmodule BezgelorWorld.Guild.BossTokens do
  @moduledoc """
  A war party's Warplot boss tokens.

  A boss token is an item (Item2 with a `housingWarplotBossTokenId`: Stormtalon, Murderbot, Kraggar, Mordechai
  Redmoon, Metal Maw, Selene, Trogun, Avatus, Ohmna, Jack Shade). Its row of HousingWarplotBossToken names the
  spell that summons the boss (`spell4IdSummon`) and the lowest upgrade tier of the boss summoner plug that may
  call it (`minimumUpgradeTierEnum`).

  The war party keeps its tokens in its vault (the war party bank, one tab): the token list the WarpartyBattle
  window shows (ServerWarPartyBossTokens, item id and count) is what lies in the vault, and using a token
  (ClientCastGuildBossToken) takes one from there and casts its summon on the player.
  """

  alias BezgelorData.Store
  alias BezgelorDb.Guilds

  @war_party 3

  @doc "The boss token row of an item, or nil."
  @spec token(integer()) :: map() | nil
  def token(item_id) do
    with {:ok, %{housing_warplot_boss_token_id: id}} when id > 0 <- Store.get(:items, item_id),
         {:ok, row} <- Store.get(:housing_warplot_boss_tokens, id) do
      row
    else
      _ -> nil
    end
  end

  @doc "The tokens in a war party's vault: `[{item_id, count}]`, by item id."
  @spec list(integer()) :: [{integer(), integer()}]
  def list(gid) do
    case Guilds.get(gid) do
      %{type: @war_party} ->
        gid
        |> Guilds.all_bank_items()
        |> Enum.filter(&token(&1.item_id))
        |> Enum.group_by(& &1.item_id, & &1.quantity)
        |> Enum.map(fn {item_id, counts} -> {item_id, Enum.sum(counts)} end)
        |> Enum.sort()

      _ ->
        []
    end
  end

  @doc """
  Take one token `item_id` from the war party's vault (one transaction). Returns `{:ok, summon_spell4_id}` or
  `{:error, reason}`.
  """
  @spec take(integer(), integer()) :: {:ok, integer()} | {:error, atom()}
  def take(gid, item_id) do
    case token(item_id) do
      %{spell4IdSummon: spell} when spell > 0 ->
        Guilds.transaction(fn ->
          Guilds.lock_data(gid) || Guilds.rollback(:not_a_guild)
          if !match?(%{type: @war_party}, Guilds.get(gid)), do: Guilds.rollback(:not_a_war_party)

          row = Enum.find(Guilds.all_bank_items(gid), &(&1.item_id == item_id and &1.quantity > 0))
          row = (row && Guilds.lock_bank_item(gid, row.id)) || Guilds.rollback(:no_token)

          if row.quantity > 1,
            do: Guilds.update_bank_item(row, %{quantity: row.quantity - 1}),
            else: Guilds.delete_bank_item(row)

          spell
        end)

      _ ->
        {:error, :not_a_boss_token}
    end
  end
end
