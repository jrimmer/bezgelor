defmodule BezgelorWorld.Quest.LootAmountsTest do
  @moduledoc """
  One kill gives as much of a quest's virtual item as a retail recording shows
  (`BezgelorWorld.Quest.LootAmounts`, GitHub #2763): "Deep-Fry Everything" (7205) asks for 60 Spider
  Legs and 5 mandibles, "Foot for a Foot" (7163) for 30 Dreg Feet. Each kill gave 1 before.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Quest.{Info, LootAmounts, QuestLog}
  alias BezgelorWorld.Zone.PlayerQuests

  @deep_fry 7205
  @legs 13_245
  @mandibles 13_246
  @foot 7163
  @feet 13_228

  # {quest, objective, creature, what the recordings show one kill to give}
  @recorded [
    {@deep_fry, @legs, 34_804, [5]},
    {@deep_fry, @legs, 34_963, [4, 5]},
    {@deep_fry, @legs, 61_772, [6]},
    {@deep_fry, @legs, 61_799, [8]},
    {@deep_fry, @mandibles, 34_808, [2]},
    {@foot, @feet, 34_738, [1, 2]},
    {@foot, @feet, 34_878, [1]},
    {@foot, @feet, 34_879, [1]},
    {@foot, @feet, 34_880, [2]},
    {@foot, @feet, 34_881, [1, 2]},
    {@foot, @feet, 34_882, [2]},
    {@foot, @feet, 61_813, [2]}
  ]

  # On the step's list, but no recording shows them: Shinysand Digger, Creeper and Tunneler, Foulflesh Thrasher.
  @not_recorded [
    {@deep_fry, @mandibles, 34_897},
    {@deep_fry, @mandibles, 34_900},
    {@deep_fry, @mandibles, 62_078},
    {@foot, @feet, 61_786}
  ]

  @spitter 34_805
  @creeper 61_772
  @stalker 34_963

  defp index(quest_id, objective_id) do
    {:ok, info} = Info.get(quest_id)
    Enum.find_index(info.objectives, &(&1.id == objective_id))
  end

  # A player on step `objective_id` with `progress` of it, the steps before it done.
  defp player(quest_id, objective_id, progress) do
    {:ok, info} = Info.get(quest_id)
    index = index(quest_id, objective_id)

    objectives =
      for {o, i} <- Enum.with_index(info.objectives) do
        cond do
          i < index -> Info.max_progress(o)
          i == index -> progress
          true -> 0
        end
      end

    %{
      character: %{id: nil, level: 41},
      guid: 1,
      quests: QuestLog.new([%{id: quest_id, state: 1, objectives: objectives}])
    }
  end

  defp after_kill(quest_id, objective_id, creature, progress \\ 0) do
    {player, _out} =
      quest_id |> player(objective_id, progress) |> PlayerQuests.creature_killed(creature)

    QuestLog.objective_progress(player.quests, quest_id, index(quest_id, objective_id))
  end

  for {quest, objective, creature, amounts} <- @recorded do
    test "creature #{creature} gives #{Enum.join(amounts, " or ")} on objective #{objective}" do
      seen =
        for _ <- 1..60,
            uniq: true,
            do: after_kill(unquote(quest), unquote(objective), unquote(creature))

      assert Enum.sort(seen) == unquote(amounts)
    end
  end

  test "a Venom Spitter gives 5, our guess" do
    assert after_kill(@deep_fry, @legs, @spitter) == 5
  end

  test "a creature of the same steps that no recording shows gives 1" do
    for {quest, objective, creature} <- @not_recorded do
      assert {creature, after_kill(quest, objective, creature)} == {creature, 1}
    end
  end

  test "any other creature or step gives 1" do
    assert LootAmounts.roll(@legs, 1) == 1
    assert LootAmounts.roll(1, @creeper) == 1
  end

  test "the count stops at the step's goal" do
    assert after_kill(@deep_fry, @legs, @creeper, 54) == 60
    assert after_kill(@deep_fry, @legs, @creeper, 57) == 60
    assert after_kill(@deep_fry, @mandibles, 34_808, 4) == 5
    assert after_kill(@foot, @feet, 61_813, 29) == 30
  end

  test "twelve Crawlers complete the legs" do
    progress =
      Enum.scan(1..12, 0, fn _, done -> after_kill(@deep_fry, @legs, 34_804, done) end)

    assert progress == Enum.to_list(5..60//5)
  end

  test "the amounts name the quest's own steps and the creatures that count for them" do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/quest_loot_amounts.json")

    for row <- path |> File.read!() |> Jason.decode!() |> Map.fetch!("amounts") do
      {:ok, info} = Info.get(row["quest_id"])
      objective = Enum.find(info.objectives, &(&1.id == row["objective_id"]))
      assert {row["creature_id"], objective.type} == {row["creature_id"], 32}

      assert LootAmounts.range(objective.id, row["creature_id"]) == {row["min"], row["max"]}

      assert after_kill(row["quest_id"], objective.id, row["creature_id"]) in row["min"]..row[
               "max"
             ]

      # A row without a recording is a guess, and only such a row.
      assert row["seen"] in ["alone", "group", "none"]
      assert row["seen"] == "none" == (row["provenance"] == "guess")
      assert row["seen"] == "none" or row["basis"] =~ "https://youtu.be/"
    end
  end
end
