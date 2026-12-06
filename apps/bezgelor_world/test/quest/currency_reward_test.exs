defmodule BezgelorWorld.Quest.CurrencyRewardTest do
  @moduledoc """
  Quest rewards paid in a character currency other than credits (Quest2Reward type 3, objectId a
  CurrencyType id). Production rolled back 272 turn-ins of five quests in a week (5091, 9026, 9028,
  9438, 9469) because the quest store knew only credits, prestige and glory, so the Crafting Voucher
  reward (CurrencyType 4) was refused and the whole turn-in undone: those quests could not be
  completed. CurrencyType 4 has a column (`crafting_vouchers`); it is now credited like the others.

  A currency the server keeps no balance for (no column; here CurrencyType 9, the Winterfest holiday
  currency) is not granted, and the turn-in still completes (logged once).
  """
  use BezgelorDb.DataCase

  alias BezgelorDb.{Characters, Quests}
  alias BezgelorWorld.Quest.{DbStore, QuestLog, Relations}
  alias BezgelorWorld.Zone.PlayerQuests

  # Two of the quests production rolled back: 9438 pays 250 Crafting Vouchers, nothing else.
  @vouchers_quest 9438
  @vouchers 250
  # A quest paying 10 of CurrencyType 9 (Winterfest), which has no column here.
  @holiday_quest 10414

  setup do
    previous = Application.fetch_env(:bezgelor_world, :quest_store)
    Application.put_env(:bezgelor_world, :quest_store, DbStore)

    on_exit(fn ->
      case previous do
        {:ok, v} -> Application.put_env(:bezgelor_world, :quest_store, v)
        :error -> Application.delete_env(:bezgelor_world, :quest_store)
      end
    end)

    {_account, character} = account_with_character()
    {:ok, _} = Characters.set_experience(character.id, 50_000, 18) |> then(&{:ok, &1})
    {:ok, character: Characters.get_character(character.id)}
  end

  defp info(character) do
    %{
      character: %{
        id: character.id,
        level: character.level,
        total_xp: character.total_xp || 0,
        rest_bonus_xp: 0,
        race: character.race,
        class: character.class,
        faction_id: 167
      },
      quests: QuestLog.new(DbStore.load(character.id)),
      guid: 1
    }
  end

  # Achieved, then handed in to its receiver.
  defp turn_in(character, quest_id, objectives) do
    DbStore.save_quest(character.id, %{
      id: quest_id,
      state: 2,
      flags: 0,
      objectives: objectives,
      reset: nil
    })

    receivers = Relations.receivers(quest_id)
    assert receivers != []
    PlayerQuests.complete(info(character), quest_id, 0, false, %{visible_creatures: receivers})
  end

  defp vouchers(character_id) do
    {:ok, currency} = Characters.get_or_create_currency(character_id)
    currency.crafting_vouchers
  end

  test "the store credits Crafting Vouchers (CurrencyType 4)", %{character: c} do
    assert DbStore.add_currency(c.id, 4, 111) == {:ok, 111}
    assert vouchers(c.id) == 111
  end

  test "a quest paying Crafting Vouchers is completed and pays them", %{character: c} do
    {_info, out} = turn_in(c, @vouchers_quest, [])

    assert out != []
    assert Quests.has_completed?(c.id, @vouchers_quest)
    assert vouchers(c.id) == @vouchers
  end

  test "a quest paying a currency with no balance is still completed", %{character: c} do
    {_info, out} = turn_in(c, @holiday_quest, [1])

    assert out != []
    assert Quests.has_completed?(c.id, @holiday_quest)
  end
end
