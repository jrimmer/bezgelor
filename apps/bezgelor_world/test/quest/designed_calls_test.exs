defmodule BezgelorWorld.Quest.DesignedCallsTest do
  @moduledoc """
  Designed communicator calls (`BezgelorWorld.Quest.DesignedCalls`): the server rings them by making the
  delivered quest Mentioned. The data file holds none since issue #986 took out 8944 ("Ability Training
  101"), which the client could not take. These tests ring a record of their own, put in place for each
  test, for 7016 (Dominion, Deradune: Quest2 flag 0x400, level 5, no Prerequisite row, no call in the
  client; its giver is Agent Lex 24627). Synchronous: the records are global (`:persistent_term`).
  """
  use ExUnit.Case, async: false

  alias BezgelorWorld.Quest.{ClientActivation, DesignedCalls, QuestLog}
  alias BezgelorWorld.Zone.PlayerQuests

  @dominion 166
  @exile 167
  @olyssia 22
  @deradune 583
  @northern_wilds 35

  @call %{
    id: "test-7016",
    questIdDelivered: 7016,
    worldZoneId: @deradune,
    minLevel: 5,
    factionId: @dominion,
    quest00: 7016,
    state00: 0
  }

  # The record removed by issue #986.
  @ability_training %{
    id: "designed-8944",
    questIdDelivered: 8944,
    worldZoneId: @northern_wilds,
    minLevel: 4,
    factionId: @exile,
    quest00: 8944,
    state00: 0
  }

  setup do
    key = {DesignedCalls, :all}
    before = :persistent_term.get(key, nil)
    :persistent_term.put(key, [@call])

    on_exit(fn ->
      if before, do: :persistent_term.put(key, before), else: :persistent_term.erase(key)
    end)

    :ok
  end

  defp deradune_info(level, overrides \\ %{}) do
    character = %{id: 7, level: level, race: 1, class: 1, faction_id: @dominion}
    Map.merge(%{character: character, quests: QuestLog.new()}, overrides)
  end

  defp state_changes(out), do: for({:player, :server_quest_state_change, _} = p <- out, do: p)

  test "the data file has no designed call (issue #986 took out 8944)" do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/designed_calls.json")
    assert DesignedCalls.parse(Jason.decode!(File.read!(path))) == []
  end

  test "a Dominion character at level 5 entering Deradune hears it: 7016 is Mentioned and its giver offers it" do
    {info, out} = PlayerQuests.zone_entered(deradune_info(5), @olyssia, @deradune)

    assert QuestLog.quest_state(info.quests, 7016) == 5
    assert [_] = state_changes(out)

    mentioned =
      Map.new(QuestLog.init_packet(info.quests).inactive, &{&1.quest_id, {&1.state, []}})

    assert {:new, 7016} in ClientActivation.dialog(24_627, mentioned)
  end

  test "the Mentioned state comes back in a relog's ServerQuestInit, and rings once" do
    {info, _} = PlayerQuests.zone_entered(deradune_info(6), @olyssia, @deradune)
    assert %{quest_id: 7016, state: 5} in QuestLog.init_packet(info.quests).inactive

    assert {_, out} = PlayerQuests.designed_calls(info)
    assert state_changes(out) == []
  end

  test "it rings when the level rises or a quest changes, not only on zone entry" do
    {info, out} = PlayerQuests.zone_entered(deradune_info(4), @olyssia, @deradune)
    assert state_changes(out) == []
    assert QuestLog.quest_state(info.quests, 7016) == nil

    info = put_in(info.character.level, 5)
    {info, out} = PlayerQuests.designed_calls(info)
    assert [_] = state_changes(out)
    assert QuestLog.quest_state(info.quests, 7016) == 5
  end

  test "it does not ring elsewhere, for a character who has the quest, or for an Exile" do
    {_, out} = PlayerQuests.zone_entered(deradune_info(5), @olyssia, 1088)
    assert state_changes(out) == []

    has = deradune_info(5, %{quests: QuestLog.new([%{id: 7016, state: 1, objectives: [0]}])})
    {info, out} = PlayerQuests.designed_calls(Map.put(has, :world_zone_id, @deradune))
    assert out == []
    assert QuestLog.quest_state(info.quests, 7016) == 1

    exile = put_in(deradune_info(5).character.faction_id, @exile)
    {info, out} = PlayerQuests.zone_entered(exile, @olyssia, @deradune)
    assert state_changes(out) == []
    assert QuestLog.quest_state(info.quests, 7016) == nil
  end

  # The client withdraws a Mention whose quest fails its availability check, the prerequisite with it, and
  # the giver does not list it: 8944's prerequisite 6232 reads "level < 1".
  test "a call for a quest the client would withdraw does not ring: 8944, whose prerequisite no player meets" do
    :persistent_term.put({DesignedCalls, :all}, [@ability_training])

    exile = %{
      character: %{id: 8, level: 4, race: 1, class: 1, faction_id: @exile},
      quests: QuestLog.new()
    }

    {info, out} = PlayerQuests.zone_entered(exile, 426, @northern_wilds)
    assert state_changes(out) == []
    assert QuestLog.quest_state(info.quests, 8944) == nil
  end

  describe "ignoring a call (ClientQuestSetIgnore: the red X in Recent Calls)" do
    test "ClientQuestSetIgnore has a handler" do
      registrations = BezgelorWorld.HandlerRegistration.registrations()

      assert {:client_quest_set_ignore, BezgelorWorld.Handler.QuestHandler.SetIgnore} in registrations
    end

    test "ignored, it leaves Recent Calls and the call does not ring again" do
      {info, _} = PlayerQuests.zone_entered(deradune_info(5), @olyssia, @deradune)
      assert QuestLog.quest_state(info.quests, 7016) == 5

      {info, out} = PlayerQuests.set_ignored(info, 7016, true)
      assert [_] = state_changes(out)
      assert QuestLog.quest_state(info.quests, 7016) == 7

      # Not Mentioned again: not on a quest change, nor at the next zone entry, nor after a relog.
      assert {info, []} = PlayerQuests.designed_calls(info)
      {info, out} = PlayerQuests.zone_entered(info, @olyssia, @deradune)
      assert state_changes(out) == []
      assert %{quest_id: 7016, state: 7} in QuestLog.init_packet(info.quests).inactive

      # Unignore from the quest log: Mentioned again.
      {info, out} = PlayerQuests.set_ignored(info, 7016, false)
      assert [_] = state_changes(out)
      assert QuestLog.quest_state(info.quests, 7016) == 5
    end
  end
end
