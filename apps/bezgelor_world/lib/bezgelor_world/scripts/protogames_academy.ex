defmodule BezgelorWorld.Scripts.ProtogamesAcademy do
  @moduledoc """
  Protogames Academy (world 3173, a level 10 dungeon, veteran 50): what the bosses' encounter scripts
  (`protogames-academy.json`, `Script.Encounter`, `Scripts.ProtogamesAcademy.*`) do not do by
  themselves. Runs once per instance. Research and the label of every value:
  `docs/research/2026-10-12-protogames-academy.md`, `docs/dungeons/protogames-academy.md`.

    * starts public event 667 (medals by points); the **opening**: the Start Button (Creature2 68339) and
      Phineas A. Rotostar (68342, the announcer) on his floating platform (68372) stand at the start. A player
      activating the button (its 3 s cast of Spell4 77481, whose RavelSignal 27389 is the server script's cue)
      completes the initiation (objective 4341), the button goes, and Phineas gives his welcome: four lines
      (texts 635784, 635960-635962), each with his talk visual 45378 (9 s, Default_Talk), one every 9 s;
    * **the platform's flights**: the world's timed splines (Spline2 of world 3173, type 1, frameTime in
      seconds, one orientation per node), 14 m above the assessment floors, chain end to end and follow the
      gauntlet: 21594 (5.5 s) after the welcome, 21600 (7.6 s) to Gromka's room, 21603 (6.3 s) back for
      Iruki; in the Seminar 21895 (10.8 s) and in the Review Zone 21992 then 22002 (5.4 + 1.7 s). Phineas
      rides it: both are moved node to node, each leg at the speed that keeps the node's time. The platform
      starts at 21594's first node; in the Seminar and the Review Zone it is put at that zone's spline start.
      The button stands at WorldLocation2 50312, a point of the start no table uses (guess);
    * **Phineas's commentary**: his lines no table refers to (the server's to send), matched to what they
      describe: the shield cycle (`Cycle`: the shield, its variant's knockdown / tether / disarm, the interrupt
      and its Moment of Opportunity, the failed cast), Iruki's Annihilate (find a safe spot), the Seminar's
      arrival (the role test, 640598 then 640601) and its three fights (Seek-N-Slaughter's bombs: burst
      damage from the DPS, 642037; Icebox's dangerous areas, 642038; Super-Invulnotron's shield, 642043),
      and the final review (642575 then 642577);
    * the **gauntlet**: seven bosses, one at a time. The rooms overlap and bosses 4-6 share an arena, so the
      first boss stands at the start and each next one is spawned (`Scripts.Expedition.phase_actions/3`, the
      spawns' `phase`) after the one before it is down. The group takes a "teleporter" between assessments
      (objectives 4500 / 4501): 20 s after a boss falls (time for the loot) everybody is put at the gather
      volume of the next assessment (`routes.transfers` of the data: Gromka's room, the first room again for
      Iruki, the Seminar, the Review Zone) and the boss appears 6 s later;
    * the **challenges** (the event holds them unless a script fails them): a death fails Immortal (4436) and
      Deathless in the Dungeon (5156); a Shield and Destroy that completes fails Can't Hold Us Back (4437);
      Gromka's Flamethrower or Flame Wave hitting a player fails Dodge This (4438); Meteor Fire, Stay Off
      Target (4439); Magma Rock or Magma Shard, Shard Shirker (4487); a Bomb-O-Tron exploding, Defuse the
      Situation (4517); the Frost Machine, Just Right (4518); a Botherbot, Botherbot Bustle (4519); more than
      six Melee Mechs at once, Scrapyard Cleanup (4934). Veteran: five Botherbots destroyed (4935) and fifteen
      Flamelings within ten seconds (4936) are counted; the four whose mechanics are not built (4930-4933) are
      failed at the start, and on normal all seven veteran-only challenges are, so that no medal points are
      given for them;
    * **Wrathbone's death** completes his objective, earns the timer bonus 4960 within 23 minutes and completes
      the event; `instance.completed` is emitted per player when the event ends (medal by points: event 667).
  """
  use BezgelorWorld.Script, map: 3173

  require Logger

  alias BezgelorData.Instances
  alias BezgelorWorld.Script.{Context, Encounter}
  alias BezgelorWorld.Scripts.Expedition

  @world 3173
  @event 667
  @initiation 4341
  @timer_bonus 4960
  @bonus_minutes 23

  # The bosses in order, with their objectives.
  @order [
    {"invulnotron", 4342},
    {"gromka", 4496},
    {"iruki", 4495},
    {"seek_n_slaughter", 4497},
    {"icebox", 4498},
    {"super_invulnotron", 4499},
    {"wrathbone", 4346}
  ]

  # Where the group is put before boss n (index in @order), if anywhere.
  @transfers %{1 => "gromka", 2 => "iruki", 3 => "seminar", 6 => "review"}

  @immortal 4436
  @deathless 5156
  @cant_hold 4437
  @dodge 4438
  @meteor 4439
  @shard 4487
  @defuse 4517
  @just_right 4518
  @bustle 4519
  @cleanup 4934
  @bother_bots 4935
  @flameling_finisher 4936
  @vet_only [4930, 4931, 4932, 4933, 4934, 4935, 4936]
  @unbuilt [4930, 4931, 4932, 4933]
  @challenges [
    @immortal,
    @deathless,
    @cant_hold,
    @dodge,
    @meteor,
    @shard,
    @defuse,
    @just_right,
    @bustle
  ]

  # spell -> the challenge a hit on a player loses (the spells of the texts of the challenges, and the field they leave)
  @hits %{
    76_209 => @dodge,
    76_221 => @dodge,
    76_269 => @meteor,
    76_278 => @meteor,
    76_532 => @meteor,
    76_999 => @shard,
    77_003 => @shard,
    77_006 => @shard,
    76_342 => @defuse,
    76_576 => @just_right,
    77_408 => @just_right,
    77_081 => @bustle,
    81_965 => @bustle
  }

  @mechs [68_242, 71_208]
  @mech_limit 6
  @botherbots [68_101, 71_213]
  @bot_goal 5
  @flamelings [67_977, 71_229]
  @flameling_goal 15
  @flameling_window_ms 10_000

  @loot_ms 20_000

  @start_button 68_339
  @phineas 68_342
  @platform 68_372
  @flights %{
    start: [21_594],
    gromka: [21_600],
    iruki: [21_603],
    seminar: [21_895],
    review: [21_992, 22_002]
  }
  @button_at 50_312
  # Phineas's lines at a moment of the run (said 9 s apart): a transfer, or the boss of that index appearing
  @lines %{
    :seminar => [640_598, 640_601],
    :review => [642_575, 642_577],
    3 => [642_037],
    4 => [642_038],
    5 => [642_043]
  }
  # Phineas's welcome; each line carries his talk visual 45378, 9 s long
  @welcome [635_784, 635_960, 635_961, 635_962]
  @line_ms 9_000
  @arrive_ms 6_000

  @doc "The public event."
  def public_event, do: @event

  @doc "The bosses in order: `{encounter id, objective}`."
  def order, do: @order

  @impl true
  def on_load(ctx) do
    instance = Context.instance(ctx)
    difficulty = (instance && instance[:difficulty]) || 0
    veteran? = difficulty == 1

    # (a challenge that cannot be earned here is failed at once, so the event does not hold it to the end)
    never = if veteran?, do: @unbuilt, else: @vet_only

    state = %{
      difficulty: difficulty,
      started_at: now(ctx),
      lost: MapSet.new(never),
      deaths: 0,
      complete: false,
      killed: [],
      bots: 0,
      flamelings: []
    }

    Logger.info(
      "[Dungeon] Protogames Academy started (difficulty #{difficulty}, #{inspect(instance && instance.owner)})",
      zone_id: @world
    )

    opening =
      platform_at(hd(@flights[:start])) ++ [{:spawn, @start_button, location(@button_at), %{}}]

    {[{:public_event, :start, @event}] ++
       opening ++ for(id <- never, do: {:public_event, :fail, @event, id}), state}
  end

  # -- the opening: the Start Button and Phineas's welcome ----------------------------------------------

  @impl true
  def on_activate(player, %{creature_id: @start_button}, _kind, ctx) do
    state = state(ctx)

    if Map.get(state, :initiated) do
      :ok
    else
      Logger.info("[Dungeon] Protogames Academy initiated by #{Map.get(player, :name)}",
        zone_id: @world
      )

      {ensure(ctx, @initiation) ++
         [{:despawn, {:creature_id, @start_button}}, {:timer, {:welcome, 0}, 0}],
       Map.put(state, :initiated, true)}
    end
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  # Phineas and his platform, put at the first node of `spline`.
  defp platform_at(spline) do
    [{pos, yaw, _} | _] = nodes(spline)

    [{:despawn, {:creature_id, @platform}}, {:despawn, {:creature_id, @phineas}}] ++
      for(id <- [@platform, @phineas], do: {:spawn, id, pos, %{yaw: yaw}})
  end

  # A spline's nodes: `{position, yaw, seconds}`.
  defp nodes(spline) do
    for n <- BezgelorData.Store.get_spline_nodes(spline) do
      yaw = 2 * :math.atan2(n.facing1, n.facing3)

      {{n.position0 / 1, n.position1 / 1, n.position2 / 1}, yaw,
       (Map.get(n, :frame_time) || Map.get(n, :frameTime) || 0.0) / 1}
    end
  end

  # The platform's flights: its splines one after the other, each leg timed by the node times.
  defp fly(flight), do: [{:timer, {:fly, @flights[flight], 0}, 0}]

  defp leg([spline | rest], i) do
    case Enum.drop(nodes(spline), i) do
      [{a, _, ta}, {b, _, tb} | _] ->
        ms = max(round((tb - ta) * 1000), 1)
        speed = max(distance(a, b) / max(tb - ta, 0.001), 0.1)

        moves =
          if distance(a, b) > 0.01,
            do: for(id <- [@platform, @phineas], do: {:move_to, {:creature_id, id}, b, speed}),
            else: []

        moves ++ [{:timer, {:fly, [spline | rest], i + 1}, ms}]

      _ ->
        if rest == [], do: [], else: [{:timer, {:fly, rest, 0}, 0}]
    end
  end

  defp distance({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) ** 2 + (y1 - y2) ** 2 + (z1 - z2) ** 2)

  defp location(id) do
    {:ok, w} = BezgelorData.get_world_location(id)
    {w.position0 / 1, w.position1 / 1, w.position2 / 1}
  end

  # -- signals ---------------------------------------------------------------------------------

  @impl true
  def on_signal(name, data, ctx), do: signal(to_string(name), data, state(ctx), ctx)

  defp boss(%{"boss" => boss}), do: boss
  defp boss(%{boss: boss}), do: to_string(boss)
  defp boss(_), do: nil

  defp signal("boss_down", data, state, ctx) do
    id = boss(data)

    case Enum.find_index(@order, fn {boss_id, _} -> boss_id == id end) do
      nil ->
        {[], state}

      index when index == length(@order) - 1 ->
        finish(%{state | killed: [id | state.killed]}, ctx)

      index ->
        {_, objective} = Enum.at(@order, index)
        Logger.info("[Dungeon] Protogames Academy: #{id} is down", zone_id: @world)

        {ensure(ctx, objective) ++ [{:timer, {:next, index + 1}, @loot_ms}],
         %{state | killed: [id | state.killed]}}
    end
  end

  defp signal("shield_failed", _data, state, ctx),
    do: fail(state, @cant_hold, "a Shield and Destroy completed", ctx)

  defp signal(_name, _data, state, _ctx), do: {[], state}

  # -- the gauntlet: the group goes on, the next boss appears -------------------------------------

  @impl true
  def on_timer({:next, index}, _data, ctx) do
    state = state(ctx)

    if state.complete do
      :ok
    else
      case @transfers[index] do
        nil ->
          spawn_boss(index, ctx)

        place ->
          [{:push, :players, position(place)}, {:timer, {:appear, index}, @arrive_ms}] ++
            platform(place) ++ lines(Map.get(@lines, String.to_atom(place), []))
      end
    end
  end

  def on_timer({:appear, index}, _data, ctx), do: spawn_boss(index, ctx)

  def on_timer({:fly, splines, i}, _data, _ctx), do: leg(splines, i)

  def on_timer({:line, [text | rest]}, _data, _ctx),
    do: [say(text) | if(rest == [], do: [], else: [{:timer, {:line, rest}, @line_ms}])]

  def on_timer({:welcome, n}, _data, _ctx) do
    case Enum.at(@welcome, n) do
      nil ->
        fly(:start)

      text ->
        [
          {:say, {:creature_id, @phineas}, {:text_id, text}},
          {:timer, {:welcome, n + 1}, @line_ms}
        ]
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  # The platform follows the group: it flies inside the first two rooms, and is put at the start of the
  # Seminar's and the Review Zone's splines.
  defp platform(place) when place in ["seminar", "review"],
    do: platform_at(hd(@flights[String.to_atom(place)])) ++ fly(String.to_atom(place))

  defp platform(place), do: fly(String.to_atom(place))

  defp spawn_boss(index, ctx) do
    difficulty = if state(ctx).difficulty == 1, do: :veteran, else: :normal
    {id, _} = Enum.at(@order, index)
    Logger.info("[Dungeon] Protogames Academy: #{id} appears", zone_id: @world)
    Expedition.phase_actions(@world, index, difficulty) ++ lines(Map.get(@lines, index, []))
  end

  defp lines([]), do: []
  defp lines(texts), do: [{:timer, {:line, texts}, 0}]

  @doc "Phineas says text `text` (an id, or a list of ids: one at random)."
  def say(text) when is_list(text), do: say(Enum.random(text))
  def say(text), do: {:say, {:creature_id, @phineas}, {:text_id, text}}

  defp position(place) do
    case Instances.for_world(@world) do
      %{"routes" => %{"transfers" => %{"positions" => %{^place => [x, y, z]}}}} ->
        {x / 1, y / 1, z / 1}

      _ ->
        raise ArgumentError, "no transfer position #{place}"
    end
  end

  # -- deaths, kills ---------------------------------------------------------------------------------

  @impl true
  def on_unit_death(%{type: :player} = player, _killer, ctx) do
    state = %{state(ctx) | deaths: state(ctx).deaths + 1}

    Logger.info("[Dungeon] Protogames Academy: #{player.name} died (#{state.deaths} deaths)",
      zone_id: @world
    )

    {immortal, state} = fail(state, @immortal, "#{player.name} died", ctx)
    {deathless, state} = fail(state, @deathless, "#{player.name} died", ctx)
    {immortal ++ deathless, state}
  end

  def on_unit_death(%{type: :creature, creature_id: id}, _killer, ctx) do
    state = state(ctx)

    cond do
      id in @botherbots and state.difficulty == 1 ->
        bots = state.bots + 1

        {if(bots <= @bot_goal,
           do: [{:public_event, :advance, @event, @bother_bots, 1}],
           else: []
         ), %{state | bots: bots}}

      id in @flamelings and state.difficulty == 1 ->
        t = now(ctx)
        recent = [t | Enum.filter(state.flamelings, &(t - &1 <= @flameling_window_ms))]

        if length(recent) >= @flameling_goal and
             not MapSet.member?(state.lost, @flameling_finisher) do
          Logger.info(
            "[Dungeon] Protogames Academy: #{@flameling_goal} Flamelings in ten seconds",
            zone_id: @world
          )

          {[{:public_event, :advance, @event, @flameling_finisher, @flameling_goal}],
           %{state | flamelings: [], lost: MapSet.put(state.lost, @flameling_finisher)}}
        else
          {[], %{state | flamelings: recent}}
        end

      true ->
        :ok
    end
  end

  def on_unit_death(_unit, _killer, _ctx), do: :ok

  # More than six Melee Mechs at once: Scrapyard Cleanup (veteran 4934, the same count on normal for the record).
  @impl true
  def on_add_to_map(%{type: :creature, creature_id: id}, ctx) when id in @mechs do
    present =
      Enum.sum(
        for mech <- @mechs, do: length(Enum.filter(Context.creatures(ctx, mech), & &1.alive?))
      )

    if present > @mech_limit,
      do: fail(state(ctx), @cleanup, "#{present} Melee Mechs at once", ctx),
      else: :ok
  end

  def on_add_to_map(_entity, _ctx), do: :ok

  # -- challenges from creature spells -------------------------------------------------------------

  @impl true
  def on_creature_spell(_caster, spell4_id, hit, ctx) do
    with objective when is_integer(objective) <- @hits[spell4_id],
         true <- Enum.any?(hit, &(Context.player(ctx, &1) != nil)) do
      fail(state(ctx), objective, "spell #{spell4_id} hit a player", ctx)
    else
      _ -> :ok
    end
  end

  # -- the end: Wrathbone down -------------------------------------------------------------------------

  defp finish(state, ctx) do
    elapsed = now(ctx) - state.started_at
    in_time? = elapsed <= @bonus_minutes * 60_000

    Logger.info(
      "[Dungeon] Protogames Academy cleared in #{div(elapsed, 1000)} s (timer bonus #{in_time?}, #{state.deaths} deaths)",
      zone_id: @world
    )

    actions =
      ensure(ctx, 4346) ++
        if(in_time?, do: [{:public_event, :advance, @event, @timer_bonus, 1}], else: []) ++
        [{:public_event, :complete, @event, :success}, {:cancel_timers}]

    {actions, %{state | complete: true}}
  end

  @impl true
  def on_public_event_finish(@event, result, ctx) do
    s = state(ctx)
    {world, _} = Context.zone(ctx)
    event = BezgelorWorld.Zone.PublicEvents.get(ctx.z).events[@event]
    points = if event, do: BezgelorWorld.PublicEvent.medal_points(event), else: 0

    medal =
      if event && result == :success, do: BezgelorWorld.PublicEvent.medal_tier(event, 0), else: 0

    won = MapSet.difference(MapSet.new(@challenges), s.lost) |> MapSet.size()

    for p <- Context.players(ctx) do
      Bezgelor.Events.emit(:instance_completed, %{
        character_id: p.character_id,
        world_id: world,
        difficulty: Encounter.difficulty(ctx),
        duration_s: div(now(ctx) - s.started_at, 1000),
        medal: medal,
        medal_points: points,
        deaths: s.deaths,
        challenges: won,
        outcome: to_string(result)
      })
    end

    Logger.info(
      "[Dungeon] Protogames Academy event finished: #{result}, medal #{medal} (#{points} points), #{s.deaths} deaths",
      zone_id: world
    )

    [{:cancel_timers}]
  end

  def on_public_event_finish(_event, _result, _ctx), do: :ok

  # -- the event's objectives ---------------------------------------------------------------------------

  # A main objective done whatever the order the group took: activated if it wasn't, then completed.
  defp ensure(ctx, objective) do
    case objective_status(ctx, objective) do
      :succeeded ->
        []

      :active ->
        [{:public_event, :advance, @event, objective, 1}]

      _ ->
        [
          {:public_event, :activate, @event, objective},
          {:public_event, :advance, @event, objective, 1}
        ]
    end
  end

  defp objective_status(ctx, objective) do
    with %{} = event <- BezgelorWorld.Zone.PublicEvents.get(ctx.z).events[@event],
         %{status: status} <- event.objectives[objective],
         do: status,
         else: (_ -> nil)
  end

  # A medal objective lost (once): the event fails the objective, the stream hears of it.
  defp fail(state, objective, reason, _ctx) do
    if MapSet.member?(state.lost, objective) or state.complete do
      {[], state}
    else
      Logger.info("[Dungeon] Protogames Academy: challenge #{objective} lost: #{reason}",
        zone_id: @world
      )

      Bezgelor.Events.emit(:encounter_mechanic, %{
        character_id: nil,
        name: "Protogames Academy",
        mechanic: "challenge #{objective}",
        outcome: "failed"
      })

      {[{:public_event, :fail, @event, objective}],
       %{state | lost: MapSet.put(state.lost, objective)}}
    end
  end
end

defmodule BezgelorWorld.Scripts.ProtogamesAcademy.FlameWave do
  @moduledoc """
  A Flame Wave (Creature2 67620 "Flame Wave - Invis Unit"), Gromka's red band that crosses the room:
  it walks from where it appeared to the mirror point across the room's middle
  (`routes.gromka_room` of the data) in 10 s (the Flame Wave channel, Spell4 76222) and casts the field
  (76221: a 10 m x 2 m square, damage every 0.5 s in the tables) every half second on the way.
  """
  use BezgelorWorld.Script, creature: 67_620

  alias BezgelorData.Instances

  @field 76_221
  @cross_ms 10_000
  @tick_ms 500

  @impl true
  def on_load(ctx) do
    with %{position: {x, y, z}} <- owner(ctx),
         %{"routes" => %{"gromka_room" => %{"center" => [cx, _, cz]}}} <-
           Instances.for_world(3173) do
      destination = {2 * cx - x, y, 2 * cz - z}
      {dx, _, dz} = destination
      distance = :math.sqrt(:math.pow(x - dx, 2) + :math.pow(z - dz, 2))

      {[
         {:set_flags, :self, %{invulnerable: true, passive: true, stationary: false}},
         {:auto_attack, :self, false},
         {:move_to, :self, destination, max(distance / (@cross_ms / 1000), 1.0)},
         {:timer, :sweep, @tick_ms}
       ], %{ticks: 0}}
    else
      _ -> {[{:despawn, :self}], %{ticks: 0}}
    end
  end

  @impl true
  def on_timer(:sweep, _data, ctx) do
    ticks = state(ctx).ticks + 1

    if ticks * @tick_ms >= @cross_ms do
      {[{:despawn, :self}], %{ticks: ticks}}
    else
      {[{:cast, :self, @field, :self}, {:timer, :sweep, @tick_ms}], %{ticks: ticks}}
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.ProtogamesAcademy.Shrapnel do
  @moduledoc """
  A Magma Shard (Creature2 68095 "Rock Shrapnel"), thrown by Wrathbone's Magma Rock: it flies outward from
  the nearest rock (Creature2 68086) for 6 s and casts the 2 m circle of Spell4 77004 (whose damage is Magma
  Shard 77006) every 1.5 s. The retail units moved along eight fixed angles for 10 s (77005-77031).
  """
  use BezgelorWorld.Script, creature: 68_095

  alias BezgelorWorld.Script.Context

  @circle 77_004
  @speed 4.0
  @fly_ms 6_000
  @tick_ms 1_500

  @impl true
  def on_load(ctx) do
    with %{position: {x, y, z}} <- owner(ctx) do
      {cx, _cy, cz} =
        case ctx
             |> Context.creatures(68_086)
             |> Enum.filter(& &1.alive?)
             |> Enum.min_by(&Context.distance(&1.position, {x, y, z}), fn -> nil end) do
          %{position: center} -> center
          nil -> {x, y, z}
        end

      {dx, dz} = {x - cx, z - cz}
      length = max(:math.sqrt(dx * dx + dz * dz), 0.001)
      distance = @speed * @fly_ms / 1000
      destination = {x + dx / length * distance, y, z + dz / length * distance}

      {[
         {:set_flags, :self, %{invulnerable: true, passive: true}},
         {:auto_attack, :self, false},
         {:move_to, :self, destination, @speed},
         {:cast, :self, @circle, :self},
         {:timer, :tick, @tick_ms}
       ], %{ms: 0}}
    else
      _ -> :ok
    end
  end

  @impl true
  def on_timer(:tick, _data, ctx) do
    ms = state(ctx).ms + @tick_ms

    if ms >= @fly_ms,
      do: {[{:despawn, :self}], %{ms: ms}},
      else: {[{:cast, :self, @circle, :self}, {:timer, :tick, @tick_ms}], %{ms: ms}}
  end

  def on_timer(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.ProtogamesAcademy.Flameling do
  @moduledoc """
  A Flameling (Creature2 67977 / 71229), Wrathbone's swarm: its death tells him (the swarm ends with the last one);
  when the transition ends and it lives it detonates (Spell4 76781 "Adds (Detonate)") and is gone.
  """
  use BezgelorWorld.Script, creature: [67_977, 71_229]

  @detonate 76_781
  @boss [67_944, 71_226]
  @gone_ms 800

  @impl true
  def on_death(_killer, ctx),
    do: for(id <- @boss, do: {:signal, {:creature_id, id}, :flameling_down, %{guid: ctx.owner}})

  @impl true
  def on_signal(name, data, ctx) when is_binary(name),
    do: on_signal(String.to_atom(name), data, ctx)

  def on_signal(:detonate, _data, ctx) do
    case owner(ctx) do
      %{alive?: true} -> [{:cast, :self, @detonate, :self}, {:timer, :gone, @gone_ms}]
      _ -> :ok
    end
  end

  def on_signal(_name, _data, _ctx), do: :ok

  @impl true
  def on_timer(:gone, _data, _ctx), do: [{:despawn, :self}]
  def on_timer(_name, _data, _ctx), do: :ok
end
