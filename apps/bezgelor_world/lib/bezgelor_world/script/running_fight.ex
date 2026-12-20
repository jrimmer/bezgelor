defmodule BezgelorWorld.Script.RunningFight do
  @moduledoc """
  A running fight: groups of creatures that run along a trail to a guard and die there, for as long
  as a player is near to see it (Whitevale's Gas 'n' Guzzle, where freebots keep coming at the
  station's guards). The places are data, `designed_running_fights.json`; this module runs any of
  them, and `BezgelorWorld.Scripts.RunningFights` starts them in their zones.

  A fight has one or more streams, each with its trail and its guard:

    * **A group.** `pairs` pairs set off `pair_gap_ms` apart, side by side, and run the trail to a
      place in front of the guard. While one waits for its turn to fall it swings at the guard.
    * **The guard** strikes every `strike_ms` and fells up to `fells` of the attackers within its
      `reach`. Its blow is staged (`{:swing, ...}`): nobody is hurt by it but the attackers, and the
      guard takes no damage. A guard that fights a player or is not there strikes nobody.
    * **The next group** sets off `rest_ms` after the last of this one fell or left.

  Attackers are ordinary creatures: one that notices a player leaves the trail and fights, and is
  worth what it always was. One the guard fells gives something only to a player who damaged it
  (the flag `hit_credit`, `Zone.Instance`).

  **Cost.** A group sets off only with a player within `watch_range` of its trail; with none the
  fight is one look at the players' positions every #{5} s per stream. At most `2 * pairs` attackers
  of a stream live at a time: every unit has its own tag, and a new one takes a tag only after the
  one before it is gone. An attacker still about `stay_ms` after it should have arrived goes, unless
  a player is fighting it.

  Designed: docs/design/designed-values.md, "Running fights".
  """

  alias BezgelorWorld.Script.Context

  require Logger

  @file_name "designed_running_fights.json"
  @check_ms 5_000
  # How far in front of the guard an attacker stops, and the arc they spread over.
  @stand_off 2.5
  @arc 2.4
  # Two of a pair run this far apart.
  @side 1.2
  # At most this many attackers swing at the guard between two of its strikes.
  @swings 3

  @type point :: {float(), float(), float()}
  @type stream :: %{name: String.t(), first_ms: pos_integer(), guard: point(), trail: [point()]}
  @type fight :: %{
          name: String.t(),
          world_id: pos_integer(),
          creature_id: pos_integer(),
          levels: [pos_integer()],
          display_info: pos_integer() | nil,
          guard_id: pos_integer(),
          pairs: pos_integer(),
          pair_gap_ms: pos_integer(),
          speed: float(),
          reach: float(),
          strike_ms: pos_integer(),
          fells: pos_integer(),
          rest_ms: pos_integer(),
          stay_ms: pos_integer(),
          watch_range: float(),
          streams: [stream()]
        }

  # -- data --------------------------------------------------------------------------

  @doc "The fights of world `world_id` (read from the file: a zone does it once, when it loads)."
  @spec fights(pos_integer()) :: [fight()]
  def fights(world_id) do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @file_name)

    with {:ok, body} <- File.read(path),
         {:ok, json} <- Jason.decode(body) do
      json |> parse() |> Enum.filter(&(&1.world_id == world_id))
    else
      error ->
        Logger.warning("[RunningFight] no fights (#{path}): #{inspect(error)}")
        []
    end
  end

  @doc false
  @spec parse(map()) :: [fight()]
  def parse(%{"fights" => fights}) do
    for f <- fights do
      %{
        name: f["name"],
        world_id: f["world_id"],
        creature_id: f["attacker"]["creature_id"],
        levels: f["attacker"]["levels"],
        display_info: f["attacker"]["display_info"],
        guard_id: f["guard_id"],
        pairs: f["pairs"],
        pair_gap_ms: f["pair_gap_ms"],
        speed: f["speed"] / 1,
        reach: f["reach"] / 1,
        strike_ms: f["strike_ms"],
        fells: f["fells"],
        rest_ms: f["rest_ms"],
        stay_ms: f["stay_ms"],
        watch_range: f["watch_range"] / 1,
        streams:
          for s <- f["streams"] do
            %{
              name: s["name"],
              first_ms: s["first_ms"],
              guard: point(s["guard"]),
              trail: Enum.map(s["trail"], &point/1)
            }
          end
      }
    end
  end

  defp point([x, y, z]), do: {x / 1, y / 1, z / 1}

  @doc "The most attackers of `fight` that live at one time."
  @spec limit(fight()) :: pos_integer()
  def limit(fight), do: 2 * fight.pairs * length(fight.streams)

  @doc "The way attacker `i` of a stream runs, from where it appears to its place before the guard."
  @spec route(stream(), non_neg_integer()) :: [point()]
  def route(stream, i) do
    [a, b | _] = stream.trail
    {sx, sz} = sideways(a, b)
    side = if rem(i, 2) == 0, do: @side / 2, else: -@side / 2
    beside = for {x, y, z} <- stream.trail, do: {x + sx * side, y, z + sz * side}
    beside ++ [place(stream, i)]
  end

  # Its place: an arc before the guard, toward where the trail comes from.
  defp place(%{guard: {gx, gy, gz}, trail: trail}, i) do
    {tx, _, tz} = List.last(trail)
    # (a step of 5 places apart, so a pair does not stand on top of the pair before it)
    turn = (rem(i * 5, 14) / 13 - 0.5) * @arc
    angle = :math.atan2(tx - gx, tz - gz) + turn
    {gx + @stand_off * :math.sin(angle), gy, gz + @stand_off * :math.cos(angle)}
  end

  defp sideways({ax, _, az}, {bx, _, bz}) do
    {dx, dz} = {bx - ax, bz - az}
    d = max(:math.sqrt(dx * dx + dz * dz), 0.01)
    {-dz / d, dx / d}
  end

  @doc "How long a run along `points` takes at the fight's speed (ms)."
  @spec run_ms(fight(), [point()]) :: pos_integer()
  def run_ms(fight, points) do
    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.reduce(0.0, fn [a, b], sum -> sum + Context.distance(a, b) end)
    |> then(&max(round(&1 / fight.speed * 1000), 1))
  end

  # -- hooks -------------------------------------------------------------------------

  # The state: the zone's fights, the attackers on the way or fighting (`out`, by tag) and when each
  # stream's next group may set off (`rest`).

  @doc "`on_load/1`: every stream's first look."
  def on_load(fights, _ctx) do
    timers =
      for f <- fights, s <- f.streams, do: {:timer, {:check, {f.name, s.name}}, s.first_ms}

    {timers, %{fights: Map.new(fights, &{&1.name, &1}), out: %{}, rest: %{}}}
  end

  @doc "`on_timer/3`: a stream's look, an attacker setting off, a guard's strike, an attacker's end."
  def on_timer({:check, key} = timer, _data, ctx) do
    state = settle(Context.state(ctx), ctx)
    {fight, stream} = find(state, key)

    if out(state, key) == [] and Map.get(state.rest, key, Context.now(ctx)) <= Context.now(ctx) and
         watched?(fight, stream, ctx) do
      group =
        for i <- 0..(2 * fight.pairs - 1),
            do: {:timer, {:set_off, key, i}, 1 + div(i, 2) * fight.pair_gap_ms}

      # (counted as out from now on, so no look sends a second group while this one sets off)
      waiting = Map.new(0..(2 * fight.pairs - 1), &{{key, &1}, :waiting})

      {[{:timer, timer, @check_ms}, {:timer, {:strike, key}, fight.strike_ms} | group],
       %{state | out: Map.merge(state.out, waiting)}}
    else
      {[{:timer, timer, @check_ms}], state}
    end
  end

  def on_timer({:set_off, key, i}, _data, ctx) do
    state = Context.state(ctx)
    {fight, stream} = find(state, key)
    tag = {key, i}
    [start | rest] = points = route(stream, i)
    level = Enum.at(fight.levels, rem(i, length(fight.levels)))

    opts =
      %{tag: tag, level: level, yaw: yaw(start, hd(rest))}
      |> then(&if(d = fight.display_info, do: Map.put(&1, :display_info, d), else: &1))

    {[
       # What is left of the one before it (a corpse nobody came for).
       {:despawn, {:spawned, tag}},
       {:spawn, fight.creature_id, start, opts},
       {:set_flags, {:spawned, tag}, %{hit_credit: true}},
       {:patrol, {:spawned, tag}, rest, %{speed: fight.speed, mode: :one_shot}},
       {:timer, {:gone, tag}, run_ms(fight, points) + fight.stay_ms}
     ], %{state | out: Map.put(state.out, tag, :out)}}
  end

  def on_timer({:strike, key} = timer, _data, ctx) do
    state = settle(Context.state(ctx), ctx)
    {fight, stream} = find(state, key)

    case out(state, key) do
      [] ->
        {end_swings(guard(fight, stream, ctx)), state}

      tags ->
        {strike(fight, stream, tags, ctx) ++ [{:timer, timer, fight.strike_ms}], state}
    end
  end

  # One that never reached the guard, or that the guard never reached. One fighting a player stays until that is over.
  def on_timer({:gone, tag} = timer, _data, ctx) do
    state = Context.state(ctx)

    case unit(ctx, tag) do
      %{in_combat?: true} -> [{:timer, timer, @check_ms}]
      nil -> {[], settle(state, ctx)}
      _ -> {[{:despawn, {:spawned, tag}}], left(state, [tag], ctx)}
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  # -- internals ---------------------------------------------------------------------

  defp find(state, {fight, stream}) do
    fight = Map.fetch!(state.fights, fight)
    {fight, Enum.find(fight.streams, &(&1.name == stream))}
  end

  defp out(state, key), do: for({{^key, _} = tag, _} <- state.out, do: tag)

  # Those that fell since the last look are out no more.
  defp settle(state, ctx) do
    left(state, for({tag, :out} <- state.out, unit(ctx, tag) == nil, do: tag), ctx)
  end

  defp left(state, [], _ctx), do: state

  defp left(state, tags, ctx) do
    state = %{state | out: Map.drop(state.out, tags)}

    for({key, _} <- tags, uniq: true, do: key)
    |> Enum.filter(&(out(state, &1) == []))
    |> Enum.reduce(state, fn key, state ->
      {fight, _} = find(state, key)
      %{state | rest: Map.put(state.rest, key, Context.now(ctx) + fight.rest_ms)}
    end)
  end

  # The living attacker with `tag`, or nil.
  defp unit(ctx, tag) do
    Enum.find_value(Context.spawned(ctx, tag), fn guid ->
      case Context.creature(ctx, guid) do
        %{alive?: true} = c -> c
        _ -> nil
      end
    end)
  end

  defp strike(fight, stream, tags, ctx) do
    with %{in_combat?: false} = guard <- guard(fight, stream, ctx),
         [_ | _] = near <-
           for(
             tag <- tags,
             %{} = c <- [unit(ctx, tag)],
             Context.distance(c.position, guard.position) <= fight.reach,
             do: c
           ) do
      {fall, stand} = Enum.split(near, fight.fells)

      [{:swing, guard.guid, hd(fall).guid}] ++
        for(c <- fall, do: {:kill, c.guid}) ++
        for(
          c <- Enum.take(stand, @swings),
          not c.in_combat?,
          do: {:swing, c.guid, guard.guid}
        )
    else
      %{} -> []
      [] -> end_swings(guard(fight, stream, ctx))
      nil -> []
    end
  end

  defp end_swings(%{in_combat?: false, guid: guid}), do: [{:swing, guid, nil}]
  defp end_swings(_guard), do: []

  defp guard(fight, stream, ctx) do
    ctx
    |> Context.creatures_in_range(stream.guard, 3.0)
    |> Enum.find(&(&1.creature_id == fight.guard_id and &1.alive?))
  end

  defp watched?(fight, stream, ctx) do
    marks = [stream.guard | stream.trail]

    Enum.any?(Context.players(ctx), fn p ->
      Enum.any?(marks, &(Context.distance(&1, p.position) <= fight.watch_range))
    end)
  end

  # A unit faces atan2(dx, dz) = yaw + pi.
  defp yaw({ax, _, az}, {bx, _, bz}), do: :math.atan2(-(bx - ax), -(bz - az))
end
