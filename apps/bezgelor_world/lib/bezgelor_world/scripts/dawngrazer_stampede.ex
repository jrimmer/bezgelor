defmodule BezgelorWorld.Scripts.DawngrazerStampede do
  @moduledoc """
  The dawngrazer stampede of the Everstar Grove (world 990): now and then a herd of Mysthoof
  Dawngrazers (Creature2 36165) runs along a path of the Mystwood Forest and knocks down the players
  it runs over, who get achievement 3500 "Hoofing It" (type 12). Nothing ran, so the achievement could not be had.

  From the client data:

    * Spell4 33658 "Dawngrazer Stampede - Everstar Grove - Knockdown" is a running dawngrazer's
      aura: 60 s, a flat +0.5 move speed (12 units/s at a creature's 8 units/s per 1.0 of speed),
      and two periodic proxies, the knockdown every 1.5 s and a camera shake every 2.5 s;
    * Spell4 33659 "Dawngrazer Stampede - Knockdown" knocks the players it reaches down for 1.5 s
      (CC state 8) and sends Ravel signal 17998 to those without achievement 3500; its area has
      no range (under 0.1 unit): a collision. Spell4 34052 "Camera Shake" reaches 50 units;
    * the client's splines hold the paths, used by nothing else: five parallel lanes (8004,
      8005, 8006, 10831, 10832, 577-680 units) from the grazing herd (around -728, -3153) to the
      north east, and three (13732-13734, about 290 units) through the pass by Tender Choshi
      (-510, -3052), where a walkthrough video of the zone's achievements says a stampede is
      sure to pass.

  This map script sends a herd down a path (`routes/0`) when a player is within `watch_range/0` of
  it, first 15-45 s after the zone loads, then every 75-135 s: runners spawn at the start of their
  lanes one after the other (`runner_interval_ms/0`), take the stampede aura (whose proxies are the
  knockdown and the camera shake), run the lane one-shot at `run_speed/0` and despawn at its end.
  Runners never aggro and take no
  damage: they are scenery, not creatures to hunt for experience and loot. A runner within `trample_distance/0` (horizontal, and `trample_height/0`
  vertical) of a live player has run them over: the script awards 3500 (`{:award, player, id}`),
  the server's side of the knockdown's Ravel signal, checked at most every
  `trample_cooldown_ms/0` per player.

  The knockdown's effects take the cast's telegraph targets (targetFlags 0x4) and the spell has no
  telegraph and no AoE constraints, so the aura's proxy finds no one; the script has the runner
  cast 33659 at the player it runs over instead.

  Designed (docs/design/designed-values.md, "Dawngrazer stampede"): that each group of lanes is
  one herd's run (the data links no lane to the creature), the herd sizes (15 and 9), the timings,
  the watch range and the collision distance; the speed and the spells are derived. Logs
  `[Stampede]`.
  """
  use BezgelorWorld.Script, map: [990]

  require Logger

  alias BezgelorData.Store
  alias BezgelorWorld.Script.Context

  @dawngrazer 36_165
  @stampede_aura 33_658
  @hoofing_it 3500

  @routes [
    {:mystwood_valley, [8004, 8005, 8006, 10_831, 10_832], 15},
    {:tender_choshi_pass, [13_732, 13_733, 13_734], 9}
  ]

  @run_speed 12.0
  @knockdown 33659
  @trample_distance 2.5
  @trample_height 4.0
  @watch_range 100.0
  @first_delay {15_000, 45_000}
  @interval {75_000, 135_000}
  @retry_ms 10_000
  @runner_interval_ms 350
  @trample_cooldown_ms 4_000

  @doc "The paths: `{name, lane spline ids, runners}`."
  def routes, do: @routes

  @doc "A running dawngrazer's speed (units/s)."
  def run_speed, do: @run_speed

  @doc "Horizontal distance at which a runner runs a player over (units, between centres)."
  def trample_distance, do: @trample_distance

  @doc "Vertical distance above which a player is not run over (units)."
  def trample_height, do: @trample_height

  @doc "Distance to a path at which a player makes its herd run (units)."
  def watch_range, do: @watch_range

  @doc "Time between two runners of a herd setting off (ms)."
  def runner_interval_ms, do: @runner_interval_ms

  @doc "Least time between two collision checks that count for a player (ms)."
  def trample_cooldown_ms, do: @trample_cooldown_ms

  @doc "The achievement being run over awards."
  def achievement, do: @hoofing_it

  @doc "A lane's points, in the client's order."
  def lane(spline_id) do
    for n <- Store.get_spline_nodes(spline_id), do: {n.position0, n.position1, n.position2}
  end

  @doc "A path's length (units)."
  def length_of(points) do
    points
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map(fn [a, b] -> Context.distance(a, b) end)
    |> Enum.sum()
  end

  @doc "Whether a runner at `runner` runs over a player at `player`."
  def trample?({rx, ry, rz}, {px, py, pz}) do
    :math.sqrt((rx - px) * (rx - px) + (rz - pz) * (rz - pz)) <= @trample_distance and
      abs(ry - py) <= @trample_height
  end

  @impl true
  def on_load(_ctx) do
    timers = for {name, _, _} <- @routes, do: {:timer, {:check, name}, between(@first_delay)}
    {timers, %{runners: %{}, trampled: %{}}}
  end

  @impl true
  def on_timer({:check, name}, _data, ctx) do
    {^name, lanes, count} = List.keyfind(@routes, name, 0)
    s = Context.state(ctx)

    cond do
      Enum.any?(s.runners, fn {_tag, r} -> r.route == name end) ->
        [{:timer, {:check, name}, @retry_ms}]

      not watched?(ctx, lanes) ->
        [{:timer, {:check, name}, @retry_ms}]

      true ->
        Logger.info("[Stampede] a herd of #{count} runs the #{name} path")

        [
          {:timer, {:check, name}, between(@interval)}
          | for(
              i <- 0..(count - 1),
              do: {:timer, {:set_off, name, i}, max(i * @runner_interval_ms, 1)}
            )
        ]
    end
  end

  def on_timer({:set_off, name, i}, _data, ctx) do
    {^name, lanes, _} = List.keyfind(@routes, name, 0)
    points = lane(Enum.at(lanes, rem(i, length(lanes))))
    tag = {:stampede, name, i}
    run_ms = round(length_of(points) / @run_speed * 1000) + 2_000
    s = Context.state(ctx)

    {[
       {:spawn, @dawngrazer, hd(points), %{tag: tag}},
       {:set_flags, {:spawned, tag}, %{passive: true, invulnerable: true}},
       {:apply_aura, {:spawned, tag}, @stampede_aura},
       {:patrol, {:spawned, tag}, tl(points), %{speed: @run_speed, mode: :one_shot}},
       {:timer, {:gone, tag}, run_ms}
     ], %{s | runners: Map.put(s.runners, tag, %{route: name})}}
  end

  def on_timer({:gone, tag}, _data, ctx) do
    s = Context.state(ctx)
    {[{:despawn, {:spawned, tag}}], %{s | runners: Map.delete(s.runners, tag)}}
  end

  def on_timer(_name, _data, _ctx), do: :ok

  @impl true
  def update(_elapsed, ctx) do
    s = Context.state(ctx)

    if s.runners == %{} do
      :ok
    else
      now = Context.now(ctx)

      runners =
        for tag <- Map.keys(s.runners),
            guid <- Context.spawned(ctx, tag),
            %{position: {_, _, _}} = c <- [Context.creature(ctx, guid)],
            do: c

      {actions, s} =
        Enum.reduce(Context.players(ctx), {[], s}, fn player, acc ->
          if player.alive?, do: player_near_runners(player, runners, now, acc), else: acc
        end)

      if actions == [], do: :ok, else: {actions, s}
    end
  end

  @impl true
  def on_remove_from_map(%{guid: guid}, ctx) do
    s = Context.state(ctx)
    {[], %{s | trampled: Map.delete(s.trampled, guid)}}
  end

  def on_remove_from_map(_entity, _ctx), do: :ok

  defp player_near_runners(player, runners, now, {actions, s}) do
    guid = player.guid

    runner =
      ready?(s.trampled, guid, now) &&
        Enum.find(runners, &trample?(&1.position, player.position))

    if runner do
      Logger.info("[Stampede] #{player.name} is run over")

      # The runner casts the knockdown at the player: a creature's spell with no telegraph hits
      # its primary target (Spell.Caster), where the aura's proxy finds no one.
      {[{:apply_aura, guid, @knockdown, runner.guid}, {:award, guid, @hoofing_it} | actions],
       %{s | trampled: Map.put(s.trampled, guid, now + @trample_cooldown_ms)}}
    else
      {actions, s}
    end
  end

  # (zone time is monotonic and can be negative: no entry means ready)
  defp ready?(until, guid, now) do
    case Map.get(until, guid) do
      nil -> true
      at -> at <= now
    end
  end

  # A player within the watch range of a point of the path's first lane (every sixth, and its end).
  defp watched?(ctx, [first | _]) do
    points = lane(first)
    marks = Enum.take_every(points, 6) ++ [List.last(points)]

    Enum.any?(Context.players(ctx), fn p ->
      Enum.any?(marks, &(Context.distance(&1, p.position) <= @watch_range))
    end)
  end

  defp between({low, high}), do: low + :rand.uniform(high - low + 1) - 1
end
