defmodule BezgelorWorld.Progress.ScriptedAwards do
  @moduledoc """
  Achievements the retail server's scripts awarded and the client table gives no counter for
  (Achievement type 12, "scripted counters and events": `BezgelorData.AchievementTypes`), so
  nothing in the event stream ever completes them, yet client data reads their state.

  Camp Icefury (quest 3963, "More Important Than Revenge"): the ship controls (Creature2 27196)
  carry `prerequisiteIdAnimState` 12979 = achievement 1296 ("Warbot Wrangler: You defeated the
  Dominion Ultrabot in Northern Wilds", Achievement type 12, zone 35) AND not in the Depart
  interaction. A character without 1296 never had it awarded, so the client's own check of the
  controls never passes. 1296 is awarded when the Warbot guarding the ships (creature 12526, the
  kill objective of quest 3487) dies and when 3487 is handed in; and, for a character that took
  3963 without either (the GM `quest add`, a character that did 3487 before this existed), when
  3963 is accepted.

  Designed (docs/design/designed-values.md, "Scripted achievements"): which events award which
  achievement is derived from the achievement's text and the quest data; that the controls'
  client check is what stopped the click is inferred, not proven in a client.
  """

  # {event kind, id} => achievements awarded
  @awards %{
    {:kill, 12_526} => [1296],
    {:quest_complete, 3487} => [1296],
    {:quest_accepted, 3963} => [1296]
  }

  @doc "The achievement ids awarded by the creature `creature_id` dying."
  @spec for_kill(non_neg_integer()) :: [non_neg_integer()]
  def for_kill(creature_id), do: Map.get(@awards, {:kill, creature_id}, [])

  @doc "The achievement ids awarded by handing in quest `quest_id`."
  @spec for_quest_complete(non_neg_integer()) :: [non_neg_integer()]
  def for_quest_complete(quest_id), do: Map.get(@awards, {:quest_complete, quest_id}, [])

  @doc "The achievement ids awarded by accepting quest `quest_id`."
  @spec for_quest_accepted(non_neg_integer()) :: [non_neg_integer()]
  def for_quest_accepted(quest_id), do: Map.get(@awards, {:quest_accepted, quest_id}, [])
end
