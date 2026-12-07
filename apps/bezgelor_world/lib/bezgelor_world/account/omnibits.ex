defmodule BezgelorWorld.Account.OmniBits do
  @moduledoc """
  OmniBits earned by playing: every experience gain (a kill, a quest, a challenge, a public event...; at
  level 50 the Elder Points that take its place) credits the account with OmniBits, up to a weekly limit.

    * **Per gain**: GameFormula 1250 (15). A Signature account gets twice that again as its bonus, sent apart
      on ServerAccountCurrencyGrant (`signature_bonus`) so the client's notice shows it.
    * **Weekly limit**: GameFormula 1251 (100 000) x reward property 33 of the account's tier (2.0 for
      Signature; 1 when the tier has no row), the client's own `nWeeklyBonusMax`. What is left of the week
      is what is credited; nothing past it.
    * **The week** starts at the weekly reset (`BezgelorWorld.Instances.Rules.reset_at/2`). What was earned
      is the sum of this source's transactions since then (reason `"experience"`), sent to the client as
      ServerOmnibitsWeeklyBonus after each credit and at world entry.
    * **What the player sees**: the OmniBits burst out of the player as loot bits (ServerLootNotify, one
      AccountCurrency bit per OmniBit, exploding at once), between the credit and the week's total.

  GM experience (ExpReason Cheat) earns nothing. Not modelled: the OmniBit boosts (the "increases OmniBit
  loot" items), and the smaller amounts low-level characters were credited.
  """

  alias BezgelorData.Store
  alias BezgelorDb.AccountCurrencies, as: Db
  alias BezgelorProtocol.Packets.World.{LootItem, ServerLootNotify, ServerOmnibitsWeeklyBonus}
  alias BezgelorWorld.Account.{Currencies, Rewards, Tier}
  alias BezgelorWorld.Instances.Rules

  @omnibits 6
  @reason "experience"
  @per_gain_formula 1250
  @weekly_formula 1251
  @weekly_property 33
  @default_per_gain 15
  @default_weekly 100_000
  @no_entitlements %{account: %{}, character: %{}}

  @doc """
  The credit for one gain, as `{base, signature_bonus}`, with `earned` already this week out of `limit`:
  the base first, then the bonus, each cut to what the week has left.
  """
  @spec split(non_neg_integer(), non_neg_integer(), 0 | 1, non_neg_integer(), non_neg_integer()) ::
          {non_neg_integer(), non_neg_integer()}
  def split(per_gain, earned, tier, limit, bonus_factor \\ 2) do
    left = max(limit - earned, 0)
    base = min(per_gain, left)
    bonus = if tier == 1, do: min(per_gain * bonus_factor, left - base), else: 0
    {base, bonus}
  end

  @doc """
  Credit the OmniBits of one experience gain: the packets for the player (empty when nothing is due).
  The credit, then the pinata the client bursts out of the player (`player_guid`; one OmniBit per bit),
  then the week's total.
  """
  @spec earn(integer() | nil, non_neg_integer() | nil) :: [struct()]
  def earn(account_id, player_guid \\ nil)

  def earn(account_id, player_guid) when is_integer(account_id) do
    tier = Tier.of(account_id)
    earned = earned_this_week(account_id)
    {base, bonus} = split(per_gain(), earned, tier, weekly_limit(tier))

    with amount when amount > 0 <- base + bonus,
         {:ok, _balance, packets} <-
           Currencies.grant(account_id, @omnibits, amount, @reason, signature_bonus: bonus) do
      packets ++ pinata(player_guid, amount) ++ [%ServerOmnibitsWeeklyBonus{earned: earned + amount}]
    else
      _ -> []
    end
  end

  def earn(_account_id, _player_guid), do: []

  @doc """
  The OmniBits bursting out of the player: ServerLootNotify owned by the player, exploding at once, one
  AccountCurrency bit (OmniBits, amount 1) per OmniBit credited. Already on the account: the bits are only
  the sight of it.
  """
  @spec pinata(non_neg_integer() | nil, non_neg_integer()) :: [ServerLootNotify.t()]
  def pinata(guid, amount) when is_integer(guid) and guid > 0 and amount > 0 do
    bit = %LootItem{type: :account_currency, item_id: @omnibits, amount: 1, can_loot: true, explosion: true}
    [%ServerLootNotify{owner_unit_id: guid, explosion: true, items: List.duplicate(bit, amount)}]
  end

  def pinata(_guid, _amount), do: []

  @doc "ServerOmnibitsWeeklyBonus for world entry."
  @spec weekly_packet(integer()) :: ServerOmnibitsWeeklyBonus.t()
  def weekly_packet(account_id), do: %ServerOmnibitsWeeklyBonus{earned: earned_this_week(account_id)}

  @doc "OmniBits the account earned from experience since this week's reset."
  @spec earned_this_week(integer(), DateTime.t()) :: non_neg_integer()
  def earned_this_week(account_id, now \\ DateTime.utc_now()),
    do: Db.gained_since(account_id, @omnibits, @reason, week_start(now))

  @doc "When the current week began: the coming weekly reset, a week back."
  @spec week_start(DateTime.t()) :: DateTime.t()
  def week_start(now), do: DateTime.add(Rules.reset_at(:weekly, now), -7 * 86_400)

  @doc "The weekly limit of a tier: GameFormula 1251 x reward property 33."
  @spec weekly_limit(0 | 1) :: non_neg_integer()
  def weekly_limit(tier),
    do: trunc(formula(@weekly_formula, @default_weekly) * Rewards.value(tier, @no_entitlements, @weekly_property, 1))

  defp per_gain, do: formula(@per_gain_formula, @default_per_gain)

  defp formula(id, default) do
    case Store.get_game_formula(id) do
      {:ok, row} -> Map.get(row, :dataint0) || default
      :error -> default
    end
  end
end
