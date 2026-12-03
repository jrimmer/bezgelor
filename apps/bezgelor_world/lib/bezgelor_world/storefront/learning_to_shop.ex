defmodule BezgelorWorld.Storefront.LearningToShop do
  @moduledoc """
  The OmniBit that "Learning to Shop" (Quest2 10510, level 3) asks the player to spend: "Purchase
  'Title: Smart Shopper' with your OmniBit from the Beginner Basics section of the In-Game Store".

  The only OmniBit the tables give a new account is the reward of "A Claim to Stake" (10525
  Exile, 10526 Dominion: Quest2Reward type 7, AccountCurrency 6 x1), which follows "The Face of
  the Enemy" (10518 / 10524) on the arkship. A character that starts on the planet never gets
  either, yet is offered Learning to Shop at level 3, and then has nothing to buy the title with.
  Production on 2026-12-03: of the 245 accounts holding 10510 unfinished, 134 had never done an
  arkship quest on any character and had never had an OmniBit.

  Designed (docs/design/designed-values.md, "Learning to Shop OmniBit"): when a character has
  Learning to Shop accepted, its account gets one OmniBit if the account has never had one
  (no OmniBit transaction ever: `BezgelorWorld.Account.Currencies.grant_first/5`). So it is
  given once per account, and never to an account that earned one from A Claim to Stake. It is
  checked when the quest is accepted and at world entry (for the characters already holding it).
  """

  alias BezgelorWorld.Account.Currencies

  require Logger

  @quest 10_510
  # AccountCurrencyType.Omnibits
  @omnibits 6
  @reason "learning_to_shop"

  @doc "Quest2 id of Learning to Shop."
  def quest_id, do: @quest

  @doc """
  The account of a character that has Learning to Shop accepted: one OmniBit if the account never
  had one. The ServerAccountCurrencyGrant packets, or `[]`.
  """
  @spec grant(integer() | nil, integer() | nil) :: [struct()]
  def grant(account_id, character_id) when is_integer(account_id) do
    details = %{quest_id: @quest, character_id: character_id}

    case Currencies.grant_first(account_id, @omnibits, 1, @reason, details: details) do
      {:ok, balance, packets} ->
        Logger.info(
          "[Store] Learning to Shop: account #{account_id} got its first OmniBit (balance #{balance})",
          character_id: character_id
        )

        packets

      {:error, :not_first} ->
        []

      {:error, reason} ->
        Logger.warning(
          "[Store] Learning to Shop OmniBit not given to account #{account_id}: #{inspect(reason)}"
        )

        []
    end
  rescue
    error ->
      Logger.error("[Store] Learning to Shop OmniBit failed: #{Exception.message(error)}")
      []
  end

  def grant(_account_id, _character_id), do: []

  @doc "At world entry: `grant/2` when the character holds Learning to Shop accepted."
  @spec world_entry(map()) :: [struct()]
  def world_entry(%{id: character_id, account_id: account_id}) when is_integer(character_id) do
    case BezgelorDb.Quests.get_quest(character_id, @quest) do
      %{state: :accepted} -> grant(account_id, character_id)
      _ -> []
    end
  end

  def world_entry(_character), do: []
end
