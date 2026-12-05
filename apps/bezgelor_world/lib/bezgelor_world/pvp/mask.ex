defmodule BezgelorWorld.Pvp.Mask do
  @moduledoc """
  Walatiki Temple's capture-the-mask rules, pure: who holds which mask, the
  score, and the timers. `BezgelorWorld.Scripts.WalatikiTemple` runs it inside
  the zone and turns its events into creatures, auras and the client's LuaEvents.

  ## The game (docs/research/2026-10-12-battlegrounds.md)

  Each team has a totem with its own mask. Neutral Moodie Masks appear at one of
  four places around the map centre, never twice at the same place until all four
  have had one (`left` holds the places not used yet). A player gets a mask by activating it
  (neutral: pick it up; an enemy totem: detach its mask, "steal"); carries it
  to the team's own totem and activates that ("socket"), which scores one for the
  team. The first team with `to_win` (5) wins; at the time limit the higher
  score wins, equal is a draw.

  A carrier who dies, leaves or logs out drops the mask where they stood:

    * a neutral mask lies there for `neutral_return_ms`, then goes back to a
      spawn point; anyone may pick it up;
    * a stolen mask lies there for `stolen_return_ms` and then goes back to
      its totem ("recovered"); its owner's team activating it sends it home
      at once; the thief's team may pick it up again.

  ## State

  `owner_state[team]` is the state of the mask that belongs to `team`'s totem:
  `:home`, `{:carried, guid, thief_team}` or `{:dropped, position, since}`.
  `neutral` is `:none`, `{:ground, position, since}` or `{:carried, guid, team}`.
  `carrying[guid]` is `{:neutral, team}` or `{:stolen, owner_team, thief_team}`.

  ## Events (the second element of every result)

  `{:neutral_spawned, position}`, `{:neutral_removed}` (a mask nobody took goes back: the creature goes),
  `{:picked_neutral, guid, team}`, `{:stolen, guid, thief_team, owner_team}`,
  `{:dropped, guid, kind, position}` (`kind` `:neutral` or `{:stolen, owner}`; the
  script puts the mask creature down), `{:picked_dropped, guid, team, owner_team}`,
  `{:recovered, owner_team, why}` (`why` `:timeout` or `:owner`), `{:socketed, guid,
  team, kind}`, `{:score, team, n}`, `{:won, team}`.
  Refusals are `{:error, reason}` and change nothing.
  """

  alias BezgelorWorld.Pvp.Rules

  defstruct rules: %{},
            spawns: [],
            left: [],
            active?: false,
            score: %{0 => 0, 1 => 0},
            neutral: :none,
            owner_state: %{0 => :home, 1 => :home},
            carrying: %{},
            next_neutral_at: nil,
            placed: %{},
            stolen_count: %{},
            winner: nil

  @type t :: %__MODULE__{}
  @type result :: {t(), [tuple()]} | {:error, atom()}

  @doc "A fresh game. `spawns` are the neutral mask positions (`{x, y, z}`); `rules` overrides `Rules.mask/0`."
  @spec new([{float(), float(), float()}], map()) :: t()
  def new(spawns, rules \\ %{}), do: %__MODULE__{spawns: spawns, rules: Map.merge(Rules.mask(), rules)}

  @doc "The match is in progress: the gates open and the first neutral mask appears."
  @spec start(t(), integer()) :: {t(), [tuple()]}
  def start(%__MODULE__{active?: true} = m, _now), do: {m, []}
  def start(%__MODULE__{} = m, now), do: spawn_neutral(%{m | active?: true}, now)

  @doc "Time passes: neutral and stolen masks time out, the next neutral mask appears."
  @spec tick(t(), integer()) :: {t(), [tuple()]}
  def tick(%__MODULE__{active?: false} = m, _now), do: {m, []}
  def tick(%__MODULE__{winner: w} = m, _now) when w != nil, do: {m, []}

  def tick(%__MODULE__{} = m, now) do
    {m, ev1} = neutral_timeout(m, now)
    {m, ev2} = stolen_timeouts(m, now)
    {m, ev3} = neutral_due(m, now)
    {m, ev1 ++ ev2 ++ ev3}
  end

  defp neutral_timeout(%{neutral: {:ground, _pos, since}} = m, now) do
    if now - since >= m.rules.neutral_return_ms do
      m = %{m | neutral: :none, next_neutral_at: now}
      {m, [{:neutral_removed}]}
    else
      {m, []}
    end
  end

  defp neutral_timeout(m, _now), do: {m, []}

  defp stolen_timeouts(m, now) do
    Enum.reduce([0, 1], {m, []}, fn owner, {m, ev} ->
      case m.owner_state[owner] do
        {:dropped, _pos, since} ->
          if now - since >= m.rules.stolen_return_ms do
            {%{m | owner_state: Map.put(m.owner_state, owner, :home)}, ev ++ [{:recovered, owner, :timeout}]}
          else
            {m, ev}
          end

        _ ->
          {m, ev}
      end
    end)
  end

  defp neutral_due(%{neutral: :none, next_neutral_at: at} = m, now) when is_integer(at) and now >= at,
    do: spawn_neutral(m, now)

  defp neutral_due(m, _now), do: {m, []}

  defp spawn_neutral(%{spawns: []} = m, _now), do: {m, []}

  # A neutral mask appears at a random place among those not used yet; once all have had one, all are free again.
  defp spawn_neutral(m, now) do
    left = if m.left == [], do: m.spawns, else: m.left
    pos = Enum.random(left)
    {%{m | neutral: {:ground, pos, now}, left: List.delete(left, pos), next_neutral_at: nil}, [{:neutral_spawned, pos}]}
  end

  # -- activations ---------------------------------------------------------------------------

  @doc "`guid` of `team` activates the neutral mask."
  @spec pickup_neutral(t(), integer(), Rules.team(), integer()) :: result()
  def pickup_neutral(%__MODULE__{} = m, guid, team, _now) do
    cond do
      not live?(m) -> {:error, :not_in_progress}
      Map.has_key?(m.carrying, guid) -> {:error, :already_carrying}
      not match?({:ground, _, _}, m.neutral) -> {:error, :no_neutral_mask}
      true -> {%{m | neutral: {:carried, guid, team}, carrying: Map.put(m.carrying, guid, {:neutral, team})}, [{:picked_neutral, guid, team}]}
    end
  end

  @doc "`guid` of `thief_team` activates the totem of `owner_team`: take its mask."
  @spec steal(t(), integer(), Rules.team(), Rules.team(), integer()) :: result()
  def steal(%__MODULE__{} = m, guid, thief_team, owner_team, _now) do
    cond do
      not live?(m) -> {:error, :not_in_progress}
      thief_team == owner_team -> {:error, :own_totem}
      Map.has_key?(m.carrying, guid) -> {:error, :already_carrying}
      m.owner_state[owner_team] != :home -> {:error, :mask_not_home}
      true ->
        m = %{
          m
          | owner_state: Map.put(m.owner_state, owner_team, {:carried, guid, thief_team}),
            carrying: Map.put(m.carrying, guid, {:stolen, owner_team, thief_team}),
            stolen_count: Map.update(m.stolen_count, guid, 1, &(&1 + 1))
        }

        {m, [{:stolen, guid, thief_team, owner_team}]}
    end
  end

  @doc """
  `guid` of `team` activates the dropped mask of `owner_team`: the owner's
  team sends it home, the other team picks it up again.
  """
  @spec pickup_dropped(t(), integer(), Rules.team(), Rules.team(), integer()) :: result()
  def pickup_dropped(%__MODULE__{} = m, guid, team, owner_team, _now) do
    case m.owner_state[owner_team] do
      {:dropped, _pos, _since} when team == owner_team ->
        {%{m | owner_state: Map.put(m.owner_state, owner_team, :home)}, [{:recovered, owner_team, :owner}]}

      {:dropped, _pos, _since} ->
        if Map.has_key?(m.carrying, guid) do
          {:error, :already_carrying}
        else
          m = %{
            m
            | owner_state: Map.put(m.owner_state, owner_team, {:carried, guid, team}),
              carrying: Map.put(m.carrying, guid, {:stolen, owner_team, team})
          }

          {m, [{:picked_dropped, guid, team, owner_team}]}
        end

      _ ->
        {:error, :no_dropped_mask}
    end
  end

  @doc "`guid` of `team` activates its own totem: a carried mask scores."
  @spec socket(t(), integer(), Rules.team(), integer()) :: result()
  def socket(%__MODULE__{} = m, guid, team, now) do
    case {live?(m), m.carrying[guid]} do
      {false, _} ->
        {:error, :not_in_progress}

      {true, nil} ->
        {:error, :not_carrying}

      {true, {:neutral, _team}} ->
        # The next neutral mask comes `neutral_respawn_ms` after one is placed.
        finish_socket(%{m | neutral: :none, next_neutral_at: now + m.rules.neutral_respawn_ms}, guid, team, :neutral)

      {true, {:stolen, owner, _thief}} ->
        finish_socket(%{m | owner_state: Map.put(m.owner_state, owner, :home)}, guid, team, {:stolen, owner})
    end
  end

  defp finish_socket(m, guid, team, kind) do
    m = %{m | carrying: Map.delete(m.carrying, guid), placed: Map.update(m.placed, guid, 1, &(&1 + 1))}
    m = %{m | score: Map.update!(m.score, team, &(&1 + 1))}
    n = m.score[team]
    events = [{:socketed, guid, team, kind}, {:score, team, n}]

    if n >= m.rules.to_win,
      do: {%{m | winner: team}, events ++ [{:won, team}]},
      else: {m, events}
  end

  @doc """
  The carrier `guid` dropped the mask (died, left, logged out, was teleported out) at
  `position`: the mask lies there. Nothing when `guid` carries nothing.
  """
  @spec drop(t(), integer(), {float(), float(), float()}, integer()) :: {t(), [tuple()]}
  def drop(%__MODULE__{} = m, guid, position, now) do
    case m.carrying[guid] do
      nil ->
        {m, []}

      {:neutral, _team} ->
        m = %{m | neutral: {:ground, position, now}, carrying: Map.delete(m.carrying, guid)}
        {m, [{:dropped, guid, :neutral, position}]}

      {:stolen, owner, _thief} ->
        m = %{
          m
          | owner_state: Map.put(m.owner_state, owner, {:dropped, position, now}),
            carrying: Map.delete(m.carrying, guid)
        }

        {m, [{:dropped, guid, {:stolen, owner}, position}]}
    end
  end

  @doc "The leader at the time limit: `{:win, team}` or `:draw`."
  @spec leader(t()) :: {:win, Rules.team()} | :draw
  def leader(%__MODULE__{score: %{0 => a, 1 => b}}) when a > b, do: {:win, 0}
  def leader(%__MODULE__{score: %{0 => a, 1 => b}}) when b > a, do: {:win, 1}
  def leader(%__MODULE__{}), do: :draw

  @doc "Is `guid` carrying a mask? `nil` or `{:neutral, team}` / `{:stolen, owner, thief}`."
  @spec carried_by(t(), integer()) :: tuple() | nil
  def carried_by(%__MODULE__{carrying: c}, guid), do: Map.get(c, guid)

  defp live?(%__MODULE__{active?: true, winner: nil}), do: true
  defp live?(_), do: false

  # -- the client's view ------------------------------------------------------------------------

  # LuaEvent.tbl: PvP_CTF_FlagSpawned 54, FlagCollected 55, FlagSocketed 56, FlagDropped 57,
  # FlagStolen 58, FlagRecovered 59, FlagStolenDroppedCollected 60.
  @doc """
  The LuaEvents (`[{event_id, arg}]`) that make the client's MatchTracker show
  an event. The arguments are read from `MatchTracker.lua` (`team` 0 Red, 1 Blue):

    * Collected: 0 Red, 1 Blue took the neutral mask;
    * Socketed: 1 Blue, 2 Red scored (the tracker removes the stolen or the held mask);
    * Dropped: 3 Blue / 4 Red dropped the neutral mask; 1 a Red thief / 2 a Blue thief dropped a stolen one;
    * Stolen: 1 Blue / 2 Red thief took a mask;
    * StolenDroppedCollected: 1 Blue / 2 Red thief picked a dropped mask up again;
    * Recovered: 1 a Red thief's dropped mask went home / 2 a Blue thief's.
  """
  @spec lua_events(tuple()) :: [{non_neg_integer(), integer()}]
  def lua_events({:neutral_spawned, _pos}), do: [{54, 0}]
  def lua_events({:picked_neutral, _guid, team}), do: [{55, team}]
  def lua_events({:stolen, _guid, thief, _owner}), do: [{58, thief_arg(thief)}]
  def lua_events({:picked_dropped, _guid, thief, _owner}), do: [{60, thief_arg(thief)}]
  def lua_events({:dropped, _guid, :neutral, _pos}), do: []
  def lua_events({:socketed, _guid, team, _kind}), do: [{56, thief_arg(team)}]
  def lua_events({:recovered, owner, _why}), do: [{59, recovered_arg(owner)}]
  def lua_events(_), do: []

  @doc "The LuaEvent for a drop: it depends on the team of the carrier."
  def lua_drop({:neutral, team}), do: [{57, if(team == 1, do: 3, else: 4)}]
  def lua_drop({:stolen, _owner, thief}), do: [{57, if(thief == 0, do: 1, else: 2)}]

  # Blue 1, Red 2 (Stolen, Socketed, StolenDroppedCollected).
  defp thief_arg(1), do: 1
  defp thief_arg(0), do: 2

  # A Red thief's dropped mask is the Blue totem's (owner 1): arg 1; a Blue thief's: 2.
  defp recovered_arg(1), do: 1
  defp recovered_arg(0), do: 2
end
