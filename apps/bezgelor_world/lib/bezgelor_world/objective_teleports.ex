defmodule BezgelorWorld.ObjectiveTeleports do
  @moduledoc """
  Quest steps that move the player where nothing in the client data does
  (`apps/bezgelor_data/priv/data/objective_teleports.json`; bez-8ta3): a "Use the Teleporter" step
  whose pad has no partner in `eldan_teleporters.json`, the Ship Controls that launch a transport
  ship, a portal whose activate spell is Activate only. The arkship's `objective_teleports`
  (`BezgelorWorld.Tutorial.Arkship`) is the same idea for one map; this table is the open world's.

  An entry is keyed by

    * an **objective** (`"objective"`): the move happens when the objective completes for the
      player (its progress reaches its maximum), whatever completed it; or
    * an **exit unit** (`"creature"`): the move happens when the unit's activation succeeds, only
      while the entry's `quest` is in the player's log (with `quest` null, for anyone: a door and
      the way back out of it). A unit has one entry per quest: one portal can serve two quests
      that return their players to different places (the Psionic Portal 52961 of "Psychic Rescue
      in Progress", Dominion 9063 and Exile 9122). The entry of a quest in the log wins over the
      unit's entry for anyone (`quest` null), which serves a player with none of its quests.

  Its destination (`to`) is a WorldLocation2 (`world_location`) or an explicit world, zone,
  position and yaw. The destination's zone is information (`world_zone`), not part of the
  teleport, as for the Eldan Teleporters: the client reports the zone it enters
  (ClientZoneChange), which credits EnterZone objectives. In another world that the server has
  no zone map for, it is the zone the player arrives in (`BezgelorProtocol.Teleport`): the
  client reported zone 0 on arriving in Palaver Point.

  Designed (docs/design/designed-values.md, "Objective teleports"); every entry says how its
  destination was derived. Missing file: no entries.
  """

  require Logger

  alias BezgelorProtocol.Teleport
  alias BezgelorWorld.Quest.Info

  @file_name "objective_teleports.json"

  @type entry :: %{
          optional(:objective) => non_neg_integer(),
          optional(:creature) => non_neg_integer(),
          quest: non_neg_integer() | nil,
          to: map(),
          label: String.t() | nil
        }

  @doc """
  The entries whose objective completed between two quest logs of a player (`old_log` and
  `new_log`, QuestLogs or nil): an objective counts once, when its progress reaches its maximum.
  """
  @spec completed(map() | nil, map() | nil, map()) :: [entry()]
  def completed(old_log, new_log, table \\ all()) do
    old_quests = quests(old_log)
    new_quests = quests(new_log)

    for {quest_id, entries} <- table.by_quest,
        new = Map.get(new_quests, quest_id),
        new != nil,
        old = Map.get(old_quests, quest_id),
        old != new,
        {:ok, info} <- [Info.get(quest_id)],
        {objective, index} <- Enum.with_index(info.objectives),
        entry = Enum.find(entries, &(&1[:objective] == objective.id)),
        entry != nil,
        done?(new, index, objective),
        not done?(old, index, objective),
        do: entry
  end

  @doc """
  The exit entry of a unit of Creature2 `creature_id` for a player with `log` (a QuestLog or
  nil), or nil: the
  unit's entry for a quest in the log (the lowest quest id when the log holds several), else
  its entry for anyone.
  """
  @spec exit_unit(non_neg_integer(), map() | nil, map()) :: entry() | nil
  def exit_unit(creature_id, log, table \\ all()) do
    for_quest =
      log
      |> quests()
      |> Map.keys()
      |> Enum.sort()
      |> Enum.find_value(&Map.get(table.units, {creature_id, &1}))

    for_quest || Map.get(table.units, {creature_id, nil})
  end

  defp quests(%{quests: quests}) when is_map(quests), do: quests
  defp quests(_), do: %{}

  defp done?(nil, _index, _objective), do: false

  defp done?(quest, index, objective),
    do:
      Enum.at(Map.get(quest, :objectives) || [], index, 0) >= max(Info.max_progress(objective), 1)

  @doc """
  The table: `%{by_quest: %{quest_id => [entry]}, units: %{{creature_id, quest_id | nil} => entry}}`.
  """
  @spec all() :: map()
  def all do
    case :persistent_term.get({__MODULE__, :all}, nil) do
      nil ->
        table = load()
        :persistent_term.put({__MODULE__, :all}, table)
        table

      table ->
        table
    end
  end

  @doc false
  def parse(%{"teleports" => list}) when is_list(list) do
    entries =
      for e <- list, to = destination(e["to"]), to != nil do
        %{
          objective: e["objective"],
          creature: e["creature"],
          quest: e["quest"],
          to: to,
          label: e["label"]
        }
      end

    %{
      by_quest:
        entries
        |> Enum.filter(& &1.objective)
        |> Enum.reject(& &1.creature)
        |> Enum.group_by(& &1.quest),
      units: for(e <- entries, e.creature, into: %{}, do: {{e.creature, e.quest}, e})
    }
  end

  def parse(_), do: %{by_quest: %{}, units: %{}}

  defp destination(%{"world_location" => id}) when is_integer(id) do
    case Teleport.world_location(id) do
      {:ok, %{zone_id: zone} = l} -> l |> Map.delete(:zone_id) |> with_zone(zone)
      :error -> nil
    end
  end

  defp destination(%{"world_id" => world, "position" => [x, y, z]} = to) do
    %{
      world_id: world,
      position: {x / 1, y / 1, z / 1},
      rotation: {(to["yaw"] || 0) * :math.pi() / 180, 0.0, 0.0}
    }
    |> with_zone(to["zone_id"])
  end

  defp destination(_), do: nil

  defp with_zone(l, zone) when is_integer(zone) and zone > 0, do: Map.put(l, :world_zone, zone)
  defp with_zone(l, _zone), do: l

  defp load do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @file_name)

    with {:ok, body} <- File.read(path),
         {:ok, json} <- Jason.decode(body) do
      parse(json)
    else
      error ->
        Logger.warning("[Teleport] No objective teleports (#{path}): #{inspect(error)}")
        parse(nil)
    end
  end
end
