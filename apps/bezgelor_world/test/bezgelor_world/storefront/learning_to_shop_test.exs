defmodule BezgelorWorld.Storefront.LearningToShopTest do
  @moduledoc """
  "Learning to Shop" (10510) asks for an OmniBit that only the arkship's "A Claim to Stake" gives;
  a character that started on the planet never had one (production 2026-12-03: 134 of the 245
  accounts holding the quest). The account gets its first OmniBit with the quest, once.
  """
  use BezgelorDb.DataCase

  alias BezgelorDb.{AccountCurrencies, Quests}
  alias BezgelorProtocol.Packets.World.ServerAccountCurrencyGrant
  alias BezgelorWorld.Rewards.Login
  alias BezgelorWorld.Storefront.LearningToShop
  alias BezgelorWorld.Zone.PlayerQuests

  @omnibits 6

  setup do
    {account, character} = account_with_character()
    {:ok, account: account, character: character}
  end

  test "an account that never had an OmniBit gets one, once", %{account: a, character: c} do
    assert [%ServerAccountCurrencyGrant{type: @omnibits, new_amount: 1}] =
             LearningToShop.grant(a.id, c.id)

    assert LearningToShop.grant(a.id, c.id) == []
    assert AccountCurrencies.balance(a.id, @omnibits) == 1
  end

  test "an account that earned one (A Claim to Stake) gets none", %{account: a, character: c} do
    {:ok, 1} = AccountCurrencies.add(a.id, @omnibits, 1, "quest")
    {:ok, 0} = AccountCurrencies.subtract(a.id, @omnibits, 1, "spend")

    assert LearningToShop.grant(a.id, c.id) == []
    assert AccountCurrencies.balance(a.id, @omnibits) == 0
  end

  test "world entry gives it to a character holding Learning to Shop", %{account: a, character: c} do
    assert LearningToShop.world_entry(c) == []

    {:ok, _} = Quests.accept_quest(c.id, LearningToShop.quest_id())

    assert [%ServerAccountCurrencyGrant{type: @omnibits, new_amount: 1}] =
             LearningToShop.world_entry(c)

    # The world entry packets carry it, and only the first time.
    assert LearningToShop.world_entry(c) == []
    refute Enum.any?(Login.packets(c), &match?(%ServerAccountCurrencyGrant{}, &1))
    assert AccountCurrencies.balance(a.id, @omnibits) == 1
  end

  test "accepting the quest gives it", %{account: a, character: c} do
    info = %{
      character: %{id: c.id, account_id: a.id, level: 3, race: 1, class: 1, faction_id: 167},
      quests: BezgelorWorld.Quest.QuestLog.new()
    }

    # Accepted as a tester's force-accept does it (QuestLog.force_accept/2): the same state change
    # as a player's accept, without the quest's client prerequisites.
    quest = LearningToShop.quest_id()
    result = BezgelorWorld.Quest.QuestLog.force_accept(info.quests, quest)
    {_info, out} = PlayerQuests.command(info, :gm_add, quest, result)

    assert Enum.any?(out, &match?({:player, :server_account_currency_grant, _}, &1))
    assert AccountCurrencies.balance(a.id, @omnibits) == 1
  end
end
