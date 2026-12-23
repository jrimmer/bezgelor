defmodule BezgelorWorld.Account.Entitlements do
  @moduledoc """
  Entitlements (NexusForever `EntitlementManager`, `AccountEntitlementManager`,
  `CharacterEntitlementManager`): counted unlocks such as CostumeSlots,
  AdditionalCostumeUnlocks, BaseCharacterSlots or ExtraBankSlots.

  An entitlement is **account** or **character** scope by its Entitlement.tbl
  `flags` (bit 0: character). `maxCount` caps it; a disabled entitlement (bit 1)
  can't be changed. Changes are checked as NexusForever does (not above the
  maximum, not below zero), stored, sent to the client
  (ServerAccountEntitlement / ServerEntitlement) and, when a reward property
  uses the entitlement, followed by ServerPremiumRewards with the new property
  values (`BezgelorWorld.Account.Rewards`).

  Every function takes a context `%{account_id: id, character_id: id | nil}`.
  Changing a character entitlement needs a character.
  """

  import Bitwise

  alias BezgelorData.Store
  alias BezgelorDb.Entitlements, as: Db
  alias BezgelorProtocol.Packets.World.{ServerAccountEntitlement, ServerEntitlement}
  alias BezgelorWorld.Account.{Rewards, Tier}
  alias BezgelorWorld.{Bank, WorldManager}

  require Logger

  @character 1
  @disabled 2

  @type ctx :: %{required(:account_id) => integer(), optional(:character_id) => integer() | nil, optional(any()) => any()}
  @type error :: :unknown | :disabled | :over_max | :below_zero | :no_character

  @doc "`:account` or `:character` for an entitlement id, or `:error`."
  @spec scope(integer()) :: :account | :character | :error
  def scope(id) do
    case Store.get_entitlement(id) do
      {:ok, %{flags: flags}} -> if (flags &&& @character) != 0, do: :character, else: :account
      :error -> :error
    end
  end

  @doc "All of Entitlement.tbl, `[%{id, max, scope, disabled?}]`."
  @spec definitions() :: [map()]
  def definitions do
    for e <- Store.list(:entitlements) |> Enum.sort_by(& &1.id) do
      %{
        id: e.id,
        max: e.maxCount,
        scope: if((e.flags &&& @character) != 0, do: :character, else: :account),
        disabled?: (e.flags &&& @disabled) != 0,
        name_text_id: Map.get(e, :localizedTextIdName, 0)
      }
    end
  end

  @doc "The counts a context has: `%{account: %{id => n}, character: %{id => n}}`."
  @spec counts(ctx()) :: Rewards.entitlements()
  def counts(ctx) do
    %{
      account: Db.list_account(ctx.account_id),
      character: if(ctx[:character_id], do: Db.list_character(ctx.character_id), else: %{})
    }
  end

  @doc "One entitlement's count for this context (0 when it has none)."
  @spec count(ctx(), integer()) :: non_neg_integer()
  def count(ctx, id) do
    case scope(id) do
      :account -> counts(ctx).account |> Map.get(id, 0)
      :character -> counts(ctx).character |> Map.get(id, 0)
      :error -> 0
    end
  end

  @doc """
  Change an entitlement's count by `delta` (positive or negative). Returns the
  new count and the packets for the client.
  """
  @spec add(ctx(), integer(), integer()) :: {:ok, non_neg_integer(), [struct()]} | {:error, error()}
  def add(ctx, id, delta) do
    with {:ok, entry, scope} <- fetch(ctx, id),
         :ok <- check_enabled(entry),
         current = count(ctx, id),
         :ok <- check_range(entry, current + delta) do
      store(ctx, id, scope, current + delta)
    end
  end

  @doc "Set an entitlement's count (admin and GM tools)."
  @spec set(ctx(), integer(), non_neg_integer()) :: {:ok, non_neg_integer(), [struct()]} | {:error, error()}
  def set(ctx, id, amount) do
    with {:ok, entry, scope} <- fetch(ctx, id),
         :ok <- check_range(entry, amount) do
      store(ctx, id, scope, amount)
    end
  end

  @doc "The packets that describe the whole account state at login: every count."
  @spec all_account_packets(ctx()) :: [struct()]
  def all_account_packets(ctx) do
    for {id, count} <- Enum.sort(Db.list_account(ctx.account_id)),
        do: %ServerAccountEntitlement{entitlement_id: id, count: count}
  end

  defp fetch(ctx, id) do
    case Store.get_entitlement(id) do
      :error ->
        {:error, :unknown}

      {:ok, entry} ->
        scope = if (entry.flags &&& @character) != 0, do: :character, else: :account

        if scope == :character and ctx[:character_id] == nil,
          do: {:error, :no_character},
          else: {:ok, entry, scope}
    end
  end

  defp check_enabled(%{flags: flags}), do: if((flags &&& @disabled) != 0, do: {:error, :disabled}, else: :ok)

  defp check_range(_entry, amount) when amount < 0, do: {:error, :below_zero}
  defp check_range(%{maxCount: max}, amount) when amount > max, do: {:error, :over_max}
  defp check_range(_entry, _amount), do: :ok

  defp store(ctx, id, scope, amount) do
    packet =
      case scope do
        :account ->
          Db.set_account(ctx.account_id, id, amount)
          %ServerAccountEntitlement{entitlement_id: id, count: amount}

        :character ->
          Db.set_character(ctx.character_id, id, amount)
          %ServerEntitlement{entitlement: id, count: amount}
      end

    rewards = reward_packet(ctx, id)
    packets = if rewards.properties == [], do: [packet], else: [packet, rewards]

    Logger.info("[Entitlement] #{scope} entitlement #{id} is now #{amount}",
      account_id: ctx.account_id,
      character_id: ctx[:character_id]
    )

    :telemetry.execute([:bezgelor, :account, :entitlement], %{count: amount}, %{id: id, scope: scope})
    {:ok, amount, packets}
  end

  # The bank window's slots are the account's and the character's own together, so they come from
  # the bank's own count, for the character that is in the world.
  defp reward_packet(ctx, id) do
    character_id = online_character(ctx.account_id) || ctx[:character_id]

    if id == Bank.entitlement() and character_id != nil do
      Bank.Slots.packet(character_id)
    else
      Rewards.packet(Tier.of(ctx.account_id), counts(ctx), only_entitlements: [id])
    end
  end

  defp online_character(account_id) do
    case WorldManager.get_session(account_id) do
      %{character_id: id} -> id
      _ -> nil
    end
  end
end
