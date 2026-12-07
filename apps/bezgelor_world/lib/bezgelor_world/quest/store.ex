defmodule BezgelorWorld.Quest.Store do
  @moduledoc """
  Persistence for a player's quests, experience and currency, used by the zone
  instance that owns the player (`BezgelorWorld.Zone.PlayerQuests`). Writes are
  made as changes happen (NexusForever saves on a timer), behind the client:
  `BezgelorWorld.Quest.DbStore` queues them on the character's writer
  (`BezgelorDb.WriteBehind`) and `load/1` waits for them, which keeps a zone
  change - leave one zone, enter the next - consistent.

  The implementation is `Application.get_env(:bezgelor_world, :quest_store)`,
  default `BezgelorWorld.Quest.DbStore`. Tests use `BezgelorWorld.Quest.MemoryStore`.

  Quests are `BezgelorWorld.Quest.QuestLog` quest maps
  (`%{id, state, flags, objectives, reset}`).
  """

  @callback load(character_id :: integer()) :: [map()]
  @callback save_quest(character_id :: integer(), quest :: map()) :: :ok
  @callback delete_quest(character_id :: integer(), quest_id :: integer()) :: :ok
  @callback complete_quest(character_id :: integer(), quest :: map()) :: :ok

  @doc "Forget quests entirely, active rows and history (the tester command `/c quest reset`); without it `delete_quest/2` is used."
  @callback forget_quests(character_id :: integer(), quest_ids :: [integer()]) :: :ok
  @optional_callbacks forget_quests: 2

  @callback save_experience(
              character_id :: integer(),
              total_xp :: integer(),
              level :: integer(),
              rest_bonus_xp :: integer()
            ) ::
              :ok
  @doc "Save a level-50 character's Elder Points: the gauge toward the next Elder Gem and the points earned in all."
  @callback save_elder_points(character_id :: integer(), gauge :: integer(), total :: integer()) :: :ok
  @callback add_currency(
              character_id :: integer(),
              currency_type :: integer(),
              amount :: integer()
            ) ::
              {:ok, new_total :: non_neg_integer()} | {:error, term()}

  @doc """
  Add `amount` of an account currency (AccountCurrencyType id) to the account:
  the new balance and the packets telling the client. `details` is stored with
  the balance change.
  """
  @callback add_account_currency(
              account_id :: integer(),
              currency_id :: integer(),
              amount :: pos_integer(),
              details :: map()
            ) ::
              {:ok, new_balance :: non_neg_integer(), packets :: [struct()]} | {:error, term()}

  @doc "The configured implementation."
  @spec impl() :: module()
  def impl, do: Application.get_env(:bezgelor_world, :quest_store, BezgelorWorld.Quest.DbStore)
end
