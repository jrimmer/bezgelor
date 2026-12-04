defmodule BezgelorWorld.Quest.Episodes do
  @moduledoc """
  A quest episode's state for a player (EpisodeState: Unknown 0, Mentioned 1, Active 2,
  Complete 3), from the states of its quests (EpisodeQuest).

  The episode's quests form steps, one per quest category (`questCategoryId`, 0 read as 1).
  A step is:

    * Complete when every quest of it that isn't optional (EpisodeQuest flags bit 0) is
      Completed;
    * else Active when one of its quests is Accepted, Achieved, Botched or Completed;
    * else Mentioned when one is Mentioned, Abandoned or Ignored;
    * else Unknown.

  The episode is Complete when every step is (an episode without quests too), else the
  highest state of its other steps.
  """

  alias BezgelorData.Store
  alias BezgelorWorld.Quest.QuestLog

  @unknown 0
  @mentioned 1
  @active 2
  @complete 3

  @doc "The EpisodeState of `episode_id` for a quest log."
  @spec state(QuestLog.t() | nil, non_neg_integer()) :: 0..3
  def state(log, episode_id) do
    steps =
      Store.list(:episode_quests)
      |> Enum.filter(&(&1.episodeId == episode_id))
      |> Enum.group_by(&category/1)
      |> Enum.map(fn {_category, rows} -> step_state(log, rows) end)

    case Enum.reject(steps, &(&1 == @complete)) do
      [] -> @complete
      open -> Enum.max(open)
    end
  end

  defp category(%{questId: quest_id}) do
    case Store.get_quest(quest_id) do
      {:ok, %{questCategoryId: c}} when is_integer(c) and c > 0 -> c
      _ -> 1
    end
  end

  defp step_state(log, rows) do
    states = Enum.map(rows, &{quest_state(log, &1.questId), Bitwise.band(&1.flags || 0, 1) == 1})
    completed = QuestLog.state(:completed)

    cond do
      Enum.all?(states, fn {state, optional?} -> optional? or state == completed end) -> @complete
      Enum.any?(states, fn {state, _} -> state in [1, 2, 3, 4] end) -> @active
      Enum.any?(states, fn {state, _} -> state in [5, 6, 7] end) -> @mentioned
      true -> @unknown
    end
  end

  defp quest_state(nil, _quest_id), do: 0
  defp quest_state(log, quest_id), do: QuestLog.quest_state(log, quest_id) || 0
end
