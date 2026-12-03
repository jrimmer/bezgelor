defmodule BezgelorWorld.Quest.PrerequisitePlayerUnitTest do
  @moduledoc """
  The path- and achievement-gated quests, accepted through
  `BezgelorWorld.Zone.PlayerQuests.accept/5`: the player unit the accept
  builds carries the character's active path and its completed achievements,
  so a character of the right path or with the achievement is no longer
  refused (`:prerequisites`) for want of the key.

  Real data, no quest or achievement id branched on:

    * quest 7361 has prerequisite 2968 (type 52 Path, Equal 1 = Settler);
    * quest 3300 has prerequisite 7455 (type 7 AchievementState, Equal 1126)
      and wants quest 3295 completed first.
  """
  use ExUnit.Case, async: false

  alias BezgelorWorld.Progress.PlayerCache
  alias BezgelorWorld.Quest.{MemoryStore, QuestLog}
  alias BezgelorWorld.Spell.{Prerequisite, Unit}
  alias BezgelorWorld.Zone.PlayerQuests

  @settler 1
  @soldier 0
  @exile 167
  @dominion 166

  # Quest 7361's giver (Creature2 35833) and 3300's (9881).
  @pioneering_league 35833
  @elder_torvak 9881

  @character_id 9601

  setup do
    MemoryStore.reset(@character_id)
    PlayerCache.delete(@character_id)

    on_exit(fn ->
      MemoryStore.reset(@character_id)
      PlayerCache.delete(@character_id)
    end)

    :ok
  end

  defp info(character \\ %{}, overrides \\ %{}) do
    info = %{
      character:
        Map.merge(
          %{
            id: @character_id,
            level: 12,
            race: 1,
            class: 1,
            faction_id: @exile,
            active_path: @soldier
          },
          character
        ),
      quests: QuestLog.new(),
      guid: 1
    }

    Map.merge(info, overrides)
  end

  defp accept(info, quest_id, visible) do
    PlayerQuests.accept(info, quest_id, PlayerQuests.no_item(), %{
      visible_creatures: MapSet.new(visible)
    })
  end

  defp state(info, quest_id), do: QuestLog.quest_state(info.quests, quest_id)

  describe "path (type 52)" do
    test "a Settler accepts a path-gated quest (7361, prerequisite 2968)" do
      # 2968 is "Path == 1" (Settler).
      assert [{52, 1, _object_id, @settler}] = conditions(2968)

      settler = info(%{active_path: @settler})
      {settler, _out} = accept(settler, 7361, [@pioneering_league])
      assert state(settler, 7361) == 1

      # The same quest is refused for another path: the condition is equal, not just present.
      soldier = info(%{active_path: @soldier})
      {soldier, _out} = accept(soldier, 7361, [@pioneering_league])
      assert state(soldier, 7361) == nil
    end

    test "a NotEqual path prerequisite holds for a character off that path" do
      # 8910 is "Path != 2" (Scientist).
      assert [{52, 2, _object_id, 2}] = conditions(8910)

      on_path = Unit.player_facts(%{id: @character_id, active_path: 2, level: 12, class: 1})

      off_path =
        Unit.player_facts(%{id: @character_id, active_path: @settler, level: 12, class: 1})

      refute Prerequisite.met?(8910, on_path)
      assert Prerequisite.met?(8910, off_path)
    end
  end

  describe "achievement state (type 7)" do
    test "a completed achievement lets the quest be accepted (3300, prerequisite 7455)" do
      assert [{7, 1, 1126, _value}] = conditions(7455)

      PlayerCache.put(@character_id, %{
        achievements: MapSet.new([1126]),
        titles: MapSet.new(),
        tradeskills: %{}
      })

      info = info(%{faction_id: @dominion}, %{quests: quests_with(3295)})
      {accepted, _out} = accept(info, 3300, [@elder_torvak])
      # Flags 1 (auto-complete): no objectives, so it is Accepted and Achieved at once.
      assert state(accepted, 3300) in [1, 2]
    end

    test "without it the same quest is refused" do
      PlayerCache.put(@character_id, %{
        achievements: MapSet.new(),
        titles: MapSet.new(),
        tradeskills: %{}
      })

      info = info(%{faction_id: @dominion}, %{quests: quests_with(3295)})
      {refused, _out} = accept(info, 3300, [@elder_torvak])
      assert state(refused, 3300) == nil
    end
  end

  # "Learning Your Trades" (level 10): prerequisite 22591 is nine "achievement == 0" conditions
  # over the Novice tradeskill achievements (1151, 1172, 1270, 1273, 1470, 1531, 3543, 3544,
  # 3545). The client reads it as "none of them" (0x14049f770 compares completion with `value`);
  # read as "all of them" it was never offered.
  describe "achievement not completed (type 7, value 0)" do
    for {quest_id, giver, faction, place} <- [
          {9019, 32_297, 166, "Deradune, Craftmaster Tullio"},
          {9024, 32_318, 166, "Ellevar, Craftmaster Tiberia Marcela"},
          {9022, 20_018, 167, "Celestion, Supervisor Wicksprout"},
          {9023, 19_958, 167, "Algoroc, Supervisor Arborgreen"}
        ] do
      @quest_id quest_id
      @giver giver
      @faction faction

      test "#{quest_id} (#{place}) is accepted at level 10 without a tradeskill, refused with one" do
        PlayerCache.put(@character_id, %{
          achievements: MapSet.new(),
          titles: MapSet.new(),
          tradeskills: %{}
        })

        {accepted, _out} = accept(info(%{faction_id: @faction, level: 10}), @quest_id, [@giver])
        assert state(accepted, @quest_id) == 1

        MemoryStore.reset(@character_id)

        PlayerCache.put(@character_id, %{
          achievements: MapSet.new([3544]),
          titles: MapSet.new(),
          tradeskills: %{}
        })

        {refused, _out} = accept(info(%{faction_id: @faction, level: 10}), @quest_id, [@giver])
        assert state(refused, @quest_id) == nil
      end
    end
  end

  # A log with quest `quest_id` completed (3300 needs 3295 first).
  defp quests_with(quest_id) do
    QuestLog.new([%{id: quest_id, state: 3, flags: 0, objectives: [], reset: nil}])
  end

  defp conditions(id) do
    {:ok, _flags, conditions} = Prerequisite.trace(id, %{})
    for {condition, _} <- conditions, do: condition
  end
end
