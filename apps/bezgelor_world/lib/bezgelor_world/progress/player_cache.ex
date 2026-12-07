defmodule BezgelorWorld.Progress.PlayerCache do
  @moduledoc """
  Each online character's completed achievements and owned titles (and its
  tradeskill tiers), for the player unit `BezgelorWorld.Spell.Unit` builds.

  Achievement- and title-gated prerequisites (Prerequisite types 7 and 288) are
  checked on the player's unit wherever an acceptance, a cast or an item use
  happens, but the achievements and titles themselves live in the character's
  `BezgelorWorld.Progress.Tracker` process. Reading them from the tracker on
  every check would make the zone wait on an unrelated process, and the two
  call sites that did read them (`Handler.ItemUseHandler`,
  `Progress.Engine.meets_fun/1`) each built their own partial unit, so a quest
  accept that didn't pass through them saw no achievements at all.

  The tracker writes the character's facts here when it starts and whenever
  they change, and removes them when it stops; a zone reads them with one ETS
  lookup, next to `BezgelorWorld.Progress.ReputationCache` (which does the same
  for reputation). A character that isn't online (no tracker) reads as having
  none.
  """

  @table __MODULE__

  @type facts :: %{
          achievements: MapSet.t(non_neg_integer()),
          achievement_bits: %{non_neg_integer() => non_neg_integer()},
          datacubes: MapSet.t(non_neg_integer()),
          zone_map: BezgelorWorld.Lore.ZoneMap.t(),
          titles: MapSet.t(non_neg_integer()),
          tradeskills: %{non_neg_integer() => non_neg_integer()}
        }

  @empty %{achievements: MapSet.new(), achievement_bits: %{}, datacubes: MapSet.new(), zone_map: %{}, titles: MapSet.new(), tradeskills: %{}}

  @doc "Create the table (once, at application start)."
  @spec init() :: :ok
  def init do
    if :ets.whereis(@table) == :undefined,
      do: :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])

    :ok
  end

  @doc "Store a character's facts."
  @spec put(integer() | nil, facts()) :: :ok
  def put(character_id, facts) when is_integer(character_id) and is_map(facts) do
    :ets.insert(@table, {character_id, facts})
    :ok
  rescue
    ArgumentError -> :ok
  end

  def put(_character_id, _facts), do: :ok

  @doc "Forget a character (its tracker stopped)."
  @spec delete(integer() | nil) :: :ok
  def delete(character_id) do
    :ets.delete(@table, character_id)
    :ok
  rescue
    ArgumentError -> :ok
  end

  @doc "A character's facts; the empty set when it has none or isn't online."
  @spec get(integer() | nil) :: facts()
  def get(character_id) when is_integer(character_id) do
    case :ets.lookup(@table, character_id) do
      [{_, facts}] -> facts
      [] -> @empty
    end
  rescue
    ArgumentError -> @empty
  end

  def get(_character_id), do: @empty

  @doc "The facts of a `BezgelorWorld.Progress.Engine` state."
  @spec facts(BezgelorWorld.Progress.Engine.t()) :: facts()
  def facts(engine) do
    %{
      achievements: MapSet.new(BezgelorWorld.Progress.Achievements.completed_ids(engine.achievements)),
      # Each achievement's 64 progress bits (data1 high, data0 low): its checklist (prerequisite 201).
      achievement_bits:
        Map.new(engine.achievements.rows, fn {id, r} ->
          {id, Bitwise.bor(Bitwise.bsl(r.data1 || 0, 32), r.data0 || 0)}
        end),
      # The datacubes the character knows (prerequisite 218).
      datacubes: BezgelorWorld.Lore.Datacubes.known_ids(get_in(engine, [Access.key(:lore, %{}), :datacubes]) || %{}),
      # The hex groups revealed per zone map (prerequisite 41: a map's explored percent).
      zone_map: get_in(engine, [Access.key(:lore, %{}), :zone_map]) || %{},
      titles: MapSet.new(BezgelorWorld.Progress.Titles.owned_ids(engine.titles)),
      tradeskills: Map.get(engine.character, :tradeskills) || %{}
    }
  end
end
