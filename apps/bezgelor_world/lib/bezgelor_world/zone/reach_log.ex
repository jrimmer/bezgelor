defmodule BezgelorWorld.Zone.ReachLog do
  @moduledoc """
  How far a player stood from a unit it used, checked and **only logged** (bez-8ta3). Nothing is
  refused and no result changes: a use from farther than the client would offer it is written as a
  `[Reach]` warning, so the logs (and a bug report's captured lines) show where the server and the
  client disagree before anyone decides to enforce it.

  The real client offers the click on a unit only within reach: its activate spell's range
  (Creature2 `activateSpellMaxRange`), else 5 m, the rule the teleporter drill plays by
  (`objective_teleports_drill_test.exs`). The server never checked, so a bot could use a unit no
  player could reach: the levelling bots passed "Last Resistance" (5594) while its Ship Controls
  stood 6 m above the dock (production reports 7 and 9). A talk or vendor interaction
  (ClientEntityInteract) uses the service reach, `BezgelorWorld.Interaction.range/0` (20 m).

  The server's position for the player trails the client's by a movement update, so a use is logged
  only past the reach plus 1 m of slack, and at most once a minute per player and unit (kept in
  the calling zone process).
  """

  require Logger

  alias BezgelorData.Store

  @default_reach 5.0
  @slack 1.0
  @every_ms 60_000
  @max_remembered 512
  @key :bezgelor_reach_log

  @type kind :: :activate | :interact

  @doc "The client's reach for a use of `kind` on a unit of Creature2 `creature_id`, in metres."
  @spec reach(kind(), integer() | nil) :: float()
  def reach(:interact, _creature_id), do: BezgelorWorld.Interaction.range() * 1.0

  def reach(:activate, creature_id) when is_integer(creature_id) do
    case Store.get_creature_full(creature_id) do
      {:ok, creature} ->
        max((Map.get(creature, :activateSpellMaxRange) || 0) * 1.0, @default_reach)

      _ ->
        @default_reach
    end
  end

  def reach(:activate, _creature_id), do: @default_reach

  @doc "The slack added to the reach before a use is logged."
  @spec slack() :: float()
  def slack, do: @slack

  @doc """
  Check a use: `:ok` when the player stood within reach (plus the slack), otherwise
  `{:far, distance, reach}`, logged as a `[Reach]` warning unless the same player used the same
  unit out of reach in the last minute. Never raises; changes nothing.

  `opts`: `:now` (monotonic milliseconds, tests).
  """
  @spec check(
          kind(),
          {number(), number(), number()},
          {number(), number(), number()},
          integer() | nil,
          non_neg_integer(),
          integer() | nil,
          keyword()
        ) :: :ok | {:far, float(), float()}
  def check(kind, player_at, unit_at, creature_id, unit_id, character_id, opts \\ []) do
    distance = distance(player_at, unit_at)
    reach = reach(kind, creature_id)

    if distance <= reach + @slack do
      :ok
    else
      now = Keyword.get_lazy(opts, :now, fn -> System.monotonic_time(:millisecond) end)

      if due?({character_id, unit_id}, now) do
        Logger.warning(
          "[Reach] character #{character_id} used unit #{unit_id} (Creature2 #{creature_id}, #{kind}) " <>
            "from #{Float.round(distance, 1)} m; the client offers it within #{reach} m " <>
            "(logged past #{reach + @slack} m, not refused)",
          character_id: character_id
        )
      end

      {:far, Float.round(distance, 2), reach}
    end
  rescue
    _ -> :ok
  end

  # Once a minute per player and unit; the table is the calling process's, trimmed to its newest entries.
  defp due?(key, now) do
    seen = Process.get(@key, %{})

    case seen do
      %{^key => at} when now - at < @every_ms ->
        false

      _ ->
        seen = Map.put(seen, key, now)

        seen =
          if map_size(seen) > @max_remembered,
            do:
              seen
              |> Enum.sort_by(&elem(&1, 1), :desc)
              |> Enum.take(div(@max_remembered, 2))
              |> Map.new(),
            else: seen

        Process.put(@key, seen)
        true
    end
  end

  defp distance({ax, ay, az}, {bx, by, bz}),
    do: :math.sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by) + (az - bz) * (az - bz))
end
