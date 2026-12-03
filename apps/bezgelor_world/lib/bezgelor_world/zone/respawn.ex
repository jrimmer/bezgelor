defmodule BezgelorWorld.Zone.Respawn do
  @moduledoc """
  How long a killed creature stays dead (pure).

  Every open-world spawn imported from NexusForever's world database carries
  the importer's placeholder, 300000 ms
  (`tools/spawn_importer/nexusforever_converter.py`). For those, a creature
  listed in `priv/data/creature_respawns.json` (Creature2 id => delay in ms)
  comes back after that delay (`for_creature/4`); any other gets a random
  time in a range chosen by its rank (Creature2Difficulty: 1-6 solo Fodder, Minion, Grunt, Challenger,
  Superior, Prime; 7-12 group; 13-24 raid). Retail timers were randomised
  ranges ("from 4-6 minutes to 30-60 seconds", "1-2 minutes"), ordinary mobs
  came back about every minute, rares in 2-15 minutes, raid trash in 4 hours
  (docs/research/2026-10-11-combat-audit.md).

  A spawn with any other time (a script's, a world boss's, a resource node's
  180000) keeps it.
  """

  @placeholder_ms 300_000

  # {min_ms, max_ms} by Creature2Difficulty id.
  @solo_trash {45_000, 75_000}
  @solo_superior {90_000, 150_000}
  @solo_prime {180_000, 360_000}
  @group {240_000, 360_000}
  @raid {14_400_000, 14_400_000}

  @doc "The importer's placeholder respawn time (ms)."
  def placeholder_ms, do: @placeholder_ms

  @doc "The range (`{min_ms, max_ms}`) for a Creature2Difficulty id (nil: solo trash)."
  @spec range(non_neg_integer() | nil) :: {pos_integer(), pos_integer()}
  def range(difficulty) when difficulty in [5], do: @solo_superior
  def range(difficulty) when difficulty in [6], do: @solo_prime
  def range(difficulty) when is_integer(difficulty) and difficulty in 7..12, do: @group
  def range(difficulty) when is_integer(difficulty) and difficulty in 13..24, do: @raid
  def range(_difficulty), do: @solo_trash

  @doc """
  The respawn delay (ms) for a spawn: its own `respawn_time_ms` unless that is
  the placeholder, else a random time in its rank's range. `random` is
  `fn min, max -> integer in min..max end`.
  """
  @spec delay(integer() | nil, non_neg_integer() | nil, (integer(), integer() -> integer())) :: integer() | nil
  def delay(respawn_ms, difficulty, random \\ &Enum.random(&1..&2))

  def delay(@placeholder_ms, difficulty, random) do
    {low, high} = range(difficulty)
    random.(low, high)
  end

  def delay(respawn_ms, _difficulty, _random), do: respawn_ms

  @doc """
  The respawn delay (ms) for a spawn of Creature2 `creature_id`: the
  creature's own delay from `creature_respawns.json` when the spawn has the
  placeholder, else `delay/3`.
  """
  @spec for_creature(integer() | nil, non_neg_integer() | nil, non_neg_integer() | nil, (integer(), integer() -> integer())) ::
          integer() | nil
  def for_creature(respawn_ms, difficulty, creature_id, random \\ &Enum.random(&1..&2))

  def for_creature(@placeholder_ms, difficulty, creature_id, random) do
    case Map.get(creature_delays(), creature_id) do
      ms when is_integer(ms) and ms > 0 -> ms
      _ -> delay(@placeholder_ms, difficulty, random)
    end
  end

  def for_creature(respawn_ms, difficulty, _creature_id, random), do: delay(respawn_ms, difficulty, random)

  @doc "Creature2 id => respawn delay (ms), read once from `creature_respawns.json` (empty without it)."
  @spec creature_delays() :: %{non_neg_integer() => pos_integer()}
  def creature_delays do
    case :persistent_term.get({__MODULE__, :delays}, nil) do
      nil ->
        delays = load_delays()
        :persistent_term.put({__MODULE__, :delays}, delays)
        delays

      delays ->
        delays
    end
  end

  defp load_delays do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/creature_respawns.json")

    with {:ok, body} <- File.read(path),
         {:ok, %{"creature_respawns" => rows}} <- Jason.decode(body) do
      for {id, ms} <- rows, {creature, ""} <- [Integer.parse(id)], is_integer(ms), into: %{}, do: {creature, ms}
    else
      _ -> %{}
    end
  end
end
