defmodule BezgelorWorld.Quest.Holdouts do
  @moduledoc """
  Quest holdouts: a CompleteEvent (25) objective whose event is a PathSoldierEvent the quest's own
  creatures fight, run by `BezgelorWorld.Scripts.PathHoldout` as a Soldier holdout is.

  "A Meeting in Darkness" (5925): objective 8924 "Complete holdout" names event 333, which is both
  a PublicEvent of another world (1895) and the PathSoldierEvent of the quest (180 s, 45 s between
  waves, 3 waves). The quest's creatures say which: the Bonebound Totem (33624) is "Q5925 - Draken
  Totem - Holdout Flag Unit", the Risen Draken Minion (27332) and Guardian (33626) are "Q5925 - ...
  - Holdout Wave Unit". A quest is one of these when its creatures carry those tags:

    * the event: the objective's data as a PathSoldierEvent row (its type and times) and its
      PathSoldierEventWave rows (how many waves);
    * the flag units ("Holdout Flag Unit"): activating one starts the holdout where it stands;
    * the wave units ("Holdout Wave Unit"): the attackers.

  A win credits the CompleteEvent objective and the quest's other required objectives that share
  its quest direction (5925's 12905 "Survive Apprentice Laveka's demonstration", direction 2301,
  which nothing else completes).

  Designed (docs/design/designed-values.md, "Paths"): how many attack in each wave, as for a
  Soldier holdout: 3 + the wave's index, the wave units in turn.
  """

  alias BezgelorData.Store

  @complete_event 25
  @wave_tag "Holdout Wave Unit"
  @flag_tag "Holdout Flag Unit"

  @doc "The holdout plan of a CompleteEvent objective (`BezgelorWorld.Quest.Info`), or nil."
  @spec plan(map()) :: map() | nil
  def plan(%{type: @complete_event, quest_id: quest_id, data: event_id}) do
    with %{waves: [_ | _] = attackers} <- units(quest_id),
         {:ok, event} <- Store.get(:path_soldier_events, event_id),
         count when count > 0 <- wave_count(event_id) do
      type = Map.get(event, :pathSoldierEventType, 0)

      %{
        event: event_id,
        type: type,
        type_name: "Quest holdout",
        max_time_between_waves: Map.get(event, :maxTimeBetweenWaves),
        max_event_time: Map.get(event, :maxEventTime),
        initial_spawn_time: Map.get(event, :initialSpawnTime),
        location: nil,
        beacons: [],
        defend: [],
        objects: [],
        boss: [],
        waves: for(i <- 0..(count - 1), do: %{wave: i, boss: false, spawns: spawns(attackers, 3 + i)})
      }
    else
      _ -> nil
    end
  end

  def plan(_objective), do: nil

  @doc "Is the objective a quest holdout (`plan/1` is not nil)?"
  @spec holdout?(map()) :: boolean()
  def holdout?(objective), do: plan(objective) != nil

  @doc "The quests whose holdout `creature_id` starts (it is one of their flag units)."
  @spec quests_flagged_by(non_neg_integer()) :: [non_neg_integer()]
  def quests_flagged_by(creature_id) do
    for {quest_id, %{flags: flags}} <- tagged(), creature_id in flags, do: quest_id
  end

  # `n` attackers, the wave units in turn: [{creature, count}].
  defp spawns(attackers, n) do
    attackers
    |> Stream.cycle()
    |> Enum.take(n)
    |> Enum.frequencies()
    |> Enum.sort()
  end

  defp wave_count(event_id),
    do: :path_soldier_event_waves |> Store.list() |> Enum.count(&(Map.get(&1, :pathSoldierEventId) == event_id))

  defp units(quest_id), do: Map.get(tagged(), quest_id)

  # quest id -> %{flags: [creature], waves: [creature]}, from the creatures' descriptions (built once).
  defp tagged do
    case :persistent_term.get({__MODULE__, :tagged}, nil) do
      nil ->
        tagged = build()
        if map_size(tagged) > 0, do: :persistent_term.put({__MODULE__, :tagged}, tagged)
        tagged

      tagged ->
        tagged
    end
  end

  defp build do
    :creatures
    |> Store.list()
    |> Enum.reduce(%{}, fn creature, acc ->
      description = Map.get(creature, :description) || ""

      kind =
        cond do
          String.contains?(description, @wave_tag) -> :waves
          String.contains?(description, @flag_tag) -> :flags
          true -> nil
        end

      case kind && Regex.run(~r/\bQ(\d+)\b/, description) do
        [_, quest] ->
          entry = Map.get(acc, String.to_integer(quest), %{flags: [], waves: []})
          Map.put(acc, String.to_integer(quest), Map.update!(entry, kind, &Enum.sort([creature.id | &1])))

        _ ->
          acc
      end
    end)
  rescue
    _ -> %{}
  end

  @doc "Drop the cached tags (after reloading static data)."
  def reset, do: :persistent_term.erase({__MODULE__, :tagged})
end
