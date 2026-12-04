defmodule BezgelorWorld.Rewards.DailyLogin do
  @moduledoc """
  The daily login reward (the client's Welcome Window "Daily Rewards" tab,
  `AccountItemLib.GetLoginDays` / `RequestDailyLoginRewards`).

  ## Reference (the client tables and Lua)

  `DailyLoginReward.tbl` has 365 rows: login day 1 to 365, each an AccountItem
  (`rewardObjectValue`; the only reward type is AccountItem) and a tier, Normal (330 days)
  or Milestone (35 days). The Lua window lists them, marks the days up to `nLoginDaysTotal`
  as taken, offers a Claim button when `nRewardsAvailable > 0`, and sends
  `ClientDailyLoginRewardsRequest`; the server answers with `ServerDailyLoginUpdate` (and
  the new items in the account inventory). It shows one reward per day. The client counts
  `nRewardsAvailable` itself, from the days logged in and the days already claimed that the
  update carries (`BezgelorProtocol.Packets.World.ServerDailyLoginUpdate`).

  ## Rules (designed, no retail record of them)

    * a **login day** is a calendar day in UTC on which any character of the account entered
      the world; each counts once. The first world entry of a new day adds one to the
      account's total days and sends the update;
    * the total is not reset by missing a day (the table is a path of 365 rewards, not a
      streak); the **streak** (consecutive days) is kept and shown but earns nothing;
    * rewards are **claimed**, not given: a claim hands over every unclaimed day up to the
      total (so a player who ignores the window for a week gets seven rewards), each into the
      account inventory, in one atomic step; there is nothing after day 365;
    * the next day becomes claimable at 00:00 UTC (`ms_until_reset/0`);
    * the premium lockbox key slot of the update is reported as Disabled: lockboxes
      are not built.
  """

  alias BezgelorData.Store
  alias BezgelorDb.DailyLogins
  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Account.Items

  require Logger

  @max_day 365
  # PremiumLockboxKeyStatus.Disabled
  @key_disabled 5
  # AccountOperation.RequestDailyLoginRewards, AccountOperationResult.Ok / GenericFail
  @op_daily 16
  @ok 0
  @generic_fail 1

  @doc "The number of reward days (365)."
  def max_day, do: @max_day

  @doc "The reward of a login day: `%{account_item_id, tier}` (tier 0 normal, 1 milestone), or nil."
  @spec reward(pos_integer()) :: %{account_item_id: pos_integer(), tier: 0 | 1} | nil
  def reward(day), do: Map.get(rewards(), day)

  @doc "All rewards by login day."
  @spec rewards() :: %{pos_integer() => map()}
  def rewards do
    case :persistent_term.get({__MODULE__, :rewards}, nil) do
      nil ->
        map =
          for r <- Store.list(:daily_login_rewards), into: %{} do
            {r.loginDay, %{account_item_id: r.rewardObjectValue, tier: r.dailyLoginRewardTierEnum}}
          end

        :persistent_term.put({__MODULE__, :rewards}, map)
        map

      map ->
        map
    end
  end

  @doc "Milliseconds until the next login day starts (00:00 UTC)."
  @spec ms_until_reset(DateTime.t()) :: non_neg_integer()
  def ms_until_reset(now \\ DateTime.utc_now()) do
    tomorrow = now |> DateTime.to_date() |> Date.add(1) |> DateTime.new!(~T[00:00:00], "Etc/UTC")
    max(DateTime.diff(tomorrow, now, :millisecond), 0)
  end

  @doc """
  Count today for the account (once per UTC day) and return the update for the client.
  Emits `reward.daily_login` when a new day was counted.
  """
  @spec world_entry(integer(), integer() | nil, Date.t()) :: struct()
  def world_entry(account_id, character_id \\ nil, today \\ Date.utc_today()) do
    {kind, row} = DailyLogins.record(account_id, today)

    if kind == :new_day do
      Logger.info("[DailyLogin] login day #{row.total_days} (streak #{row.streak_days})",
        account_id: account_id,
        character_id: character_id
      )

      :telemetry.execute([:bezgelor, :reward, :daily_login], %{total_days: row.total_days}, %{streak: row.streak_days})

      Bezgelor.Events.emit(:reward_daily_login, %{
        account_id: account_id,
        character_id: character_id,
        total_days: row.total_days,
        streak_days: row.streak_days
      })
    end

    update(row)
  end

  @doc "The current ServerDailyLoginUpdate for an account."
  @spec packet(integer()) :: struct()
  def packet(account_id), do: update(DailyLogins.get(account_id))

  defp update(nil), do: %World.ServerDailyLoginUpdate{next_notify_ms: ms_until_reset(), key_status: @key_disabled}

  # The client works out what is waiting itself: the reward days after `claimed_days` up to
  # `login_days_total` (see ServerDailyLoginUpdate). Its Claim button sends nothing when that
  # range is empty, so the claimed count goes here, never the waiting count.
  defp update(row) do
    %World.ServerDailyLoginUpdate{
      login_days_total: row.total_days,
      streak_days: row.streak_days,
      claimed_days: min(row.claimed_through, @max_day),
      next_notify_ms: ms_until_reset(),
      key_status: @key_disabled
    }
  end

  @doc "How many days of rewards are waiting."
  @spec available(map() | nil) :: non_neg_integer()
  def available(nil), do: 0
  def available(row), do: max(min(row.total_days, @max_day) - row.claimed_through, 0)

  @doc """
  Claim every waiting day (`ClientDailyLoginRewardsRequest`): the days' account items go to
  the account inventory. Returns `{packets, effects}`.
  """
  @spec claim(map()) :: {[struct()], [atom()]}
  def claim(ctx) do
    case DailyLogins.claim(ctx.account_id, @max_day) do
      {:ok, from, to} ->
        grants = for day <- from..to, reward = reward(day), do: {day, reward}

        {packets, failed} =
          Enum.reduce(grants, {[], []}, fn {day, reward}, {packets, failed} ->
            case Items.grant(ctx.account_id, reward.account_item_id) do
              {:ok, p} -> {packets ++ p, failed}
              {:error, reason} -> {packets, [{day, reason} | failed]}
            end
          end)

        if failed != [],
          do: Logger.error("[DailyLogin] days #{inspect(failed)} could not be granted", account_id: ctx.account_id)

        Logger.info("[DailyLogin] claimed days #{from}..#{to}",
          account_id: ctx.account_id,
          character_id: ctx[:character_id]
        )

        :telemetry.execute([:bezgelor, :reward, :daily_claimed], %{days: to - from + 1}, %{})

        Bezgelor.Events.emit(:reward_daily_claimed, %{
          account_id: ctx.account_id,
          character_id: ctx[:character_id],
          from_day: from,
          to_day: to,
          account_item_ids: Enum.map(grants, fn {_day, r} -> r.account_item_id end),
          source: :reward
        })

        {packets ++ [packet(ctx.account_id), %World.ServerAccountOperationResult{operation: @op_daily, result: @ok}], []}

      {:error, :nothing_to_claim} ->
        Logger.warning("[DailyLogin] claim with nothing waiting", account_id: ctx.account_id)
        {[packet(ctx.account_id), %World.ServerAccountOperationResult{operation: @op_daily, result: @generic_fail}], []}
    end
  end
end
