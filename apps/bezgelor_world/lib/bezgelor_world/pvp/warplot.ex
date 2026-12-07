defmodule BezgelorWorld.Pvp.Warplot do
  @moduledoc """
  A Warplot match's rules, pure: each team's Energy and Nano-Paks, its two generators, the Nano-Pak nodes,
  and the winner. `BezgelorWorld.Scripts.WarplotMatch` runs it in the zone and turns its events into the
  public event's objectives (what the Warplots window draws).

  ## The game

  Each team (Red 0, Blue 1) starts with an Energy pool and an empty Nano-Pak pool. Energy drains when:

    * a player of the team dies,
    * one of its plugs is destroyed,
    * its generator is destroyed,
    * and, every second, by its Warplot's upkeep (the same for every Warplot since the 3 February 2015 update).

  A team whose Energy reaches 0, or whose two generators are both destroyed, loses. At the time limit the team
  with more Energy wins (equal: a draw).

  Five Nano-Pak nodes stand on the field. A node is captured by standing near it with no enemy: the capture takes
  `capture_s` seconds of uncontested presence; a captured node gives its owner `node_paks` Nano-Paks every second.

  ## Values

  The Energy pool (10,000) is the client's: PublicEventObjective 1494 / 1495 "Your Remaining Energy", count 10000.
  The drains, the capture time and the node income are **designed** (the income is set so that the plug abilities,
  375 to 1,075 Nano-Paks each in their Spell4 costs, can be used a few times a match) (the public record names what drains Energy
  but not by how much): `defaults/0`.
  """

  @defaults %{
    energy: 10_000,
    upkeep_per_s: 2,
    death: 40,
    plug_destroyed: 500,
    generator_destroyed: 2_500,
    capture_s: 10,
    node_paks: 10
  }

  defstruct rules: @defaults,
            energy: %{0 => 10_000, 1 => 10_000},
            paks: %{0 => 0, 1 => 0},
            generators: %{0 => %{north: true, south: true}, 1 => %{north: true, south: true}},
            nodes: %{},
            winner: nil

  @type team :: 0 | 1
  @type t :: %__MODULE__{}

  @doc "The designed values (see the moduledoc)."
  def defaults, do: @defaults

  @doc "A match with `node_ids` (the Nano-Pak nodes); `rules` overrides `defaults/0`."
  @spec new([term()], map()) :: t()
  def new(node_ids, rules \\ %{}) do
    rules = Map.merge(@defaults, rules)

    %__MODULE__{
      rules: rules,
      energy: %{0 => rules.energy, 1 => rules.energy},
      nodes: Map.new(node_ids, &{&1, %{owner: nil, progress: 0, by: nil}})
    }
  end

  @doc "A player of `team` died."
  @spec death(t(), team()) :: {t(), [tuple()]}
  def death(m, team), do: drain(m, team, m.rules.death)

  @doc "A plug of `team` was destroyed."
  @spec plug_destroyed(t(), team()) :: {t(), [tuple()]}
  def plug_destroyed(m, team), do: drain(m, team, m.rules.plug_destroyed)

  @doc "Generator `side` (`:north` / `:south`) of `team` was destroyed."
  @spec generator_destroyed(t(), team(), :north | :south) :: {t(), [tuple()]}
  def generator_destroyed(%{winner: nil} = m, team, side) do
    if m.generators[team][side] do
      m = put_in(m.generators[team][side], false)
      {m, events} = drain(m, team, m.rules.generator_destroyed)
      events = [{:generator_destroyed, team, side} | events]

      if m.winner == nil and not Enum.any?(Map.values(m.generators[team])),
        do: {%{m | winner: other(team)}, events ++ [{:won, other(team), :generators}]},
        else: {m, events}
    else
      {m, []}
    end
  end

  def generator_destroyed(m, _team, _side), do: {m, []}

  @doc """
  One second: upkeep for both teams, node capture from `present` (`%{node_id => %{0 => n, 1 => n}}`, the
  living players of each team near each node) and node income.
  """
  @spec tick(t(), map()) :: {t(), [tuple()]}
  def tick(%{winner: nil} = m, present) do
    {m, e1} = drain(m, 0, m.rules.upkeep_per_s)
    {m, e2} = drain(m, 1, m.rules.upkeep_per_s)
    {m, e3} = capture(m, present)
    {m, e4} = income(m)
    {m, e1 ++ e2 ++ e3 ++ e4}
  end

  def tick(m, _present), do: {m, []}

  @doc "The time ran out: the team with more Energy wins, equal is a draw."
  @spec time_up(t()) :: {t(), [tuple()]}
  def time_up(%{winner: nil} = m) do
    winner =
      cond do
        m.energy[0] > m.energy[1] -> 0
        m.energy[1] > m.energy[0] -> 1
        true -> :draw
      end

    {%{m | winner: winner}, [{:won, winner, :time}]}
  end

  def time_up(m), do: {m, []}

  @doc "Spend `n` Nano-Paks of `team` (repairs, upgrades, plug abilities); `{:error, :not_enough}` without them."
  @spec spend(t(), team(), non_neg_integer()) :: {:ok, t()} | {:error, :not_enough}
  def spend(m, team, n) do
    if m.paks[team] >= n, do: {:ok, put_in(m.paks[team], m.paks[team] - n)}, else: {:error, :not_enough}
  end

  @doc """
  Is `team`'s base open to its enemy (its generators' forcefield down)? Since the 3 February 2015 update a team
  must hold a node on its own side, the centre node and a node on the enemy's side to enter the enemy's base.
  `sides` maps each node to `0` (Red's side), `1` (Blue's side) or `:center`.
  """
  @spec base_open?(t(), team(), map()) :: boolean()
  def base_open?(m, team, sides) do
    enemy = other(team)
    held = for {id, %{owner: ^enemy}} <- m.nodes, do: Map.get(sides, id)
    enemy in held and :center in held and team in held
  end

  @doc "The other team."
  def other(0), do: 1
  def other(1), do: 0

  # -- internals -----------------------------------------------------------------------------

  defp drain(%{winner: nil} = m, team, n) when n > 0 do
    left = max(m.energy[team] - n, 0)
    m = put_in(m.energy[team], left)
    events = [{:energy, team, left}]

    if left == 0,
      do: {%{m | winner: other(team)}, events ++ [{:won, other(team), :energy}]},
      else: {m, events}
  end

  defp drain(m, _team, _n), do: {m, []}

  defp capture(m, present) do
    Enum.reduce(m.nodes, {m, []}, fn {id, node}, {m, events} ->
      counts = Map.get(present, id, %{})
      red = Map.get(counts, 0, 0)
      blue = Map.get(counts, 1, 0)

      team =
        cond do
          red > 0 and blue == 0 -> 0
          blue > 0 and red == 0 -> 1
          true -> nil
        end

      cond do
        # contested or empty: the capture in progress stops
        team == nil ->
          {put_in(m.nodes[id], %{node | progress: 0, by: nil}), events}

        team == node.owner ->
          {put_in(m.nodes[id], %{node | progress: 0, by: nil}), events}

        true ->
          progress = if node.by == team, do: node.progress + 1, else: 1

          if progress >= m.rules.capture_s,
            do: {put_in(m.nodes[id], %{owner: team, progress: 0, by: nil}), events ++ [{:node_captured, id, team}]},
            else: {put_in(m.nodes[id], %{node | progress: progress, by: team}), events}
      end
    end)
  end

  defp income(m) do
    Enum.reduce([0, 1], {m, []}, fn team, {m, events} ->
      owned = Enum.count(m.nodes, fn {_id, n} -> n.owner == team end)

      if owned > 0 do
        paks = m.paks[team] + owned * m.rules.node_paks
        {put_in(m.paks[team], paks), events ++ [{:paks, team, paks}]}
      else
        {m, events}
      end
    end)
  end
end
