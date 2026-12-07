defmodule BezgelorWorld.Scripts.StormtalonsLair.Aethros do
  @moduledoc """
  Aethros (objective 313; Creature2 17166 / 32703): the encounter block in
  `stormtalons-lair.json` plus the Air Shift / Tempest cycle. Research:
  `docs/dungeons/stormtalons-lair.md`.

    * **75% and 25%** (reference [AE]): Air Shift (Spell4 26621): he can't be
      hurt and stops fighting; 3 Gusts of Aethros (17316 / 34707; reference [AE],
      4 per [GS]) attack the group. The Swift Sweeper challenges watch them (map
      script).
    * **The Gusts dead**: the group is pulled to the arena's west entrance
      (Spell4 45341 -> WorldLocation2 28443, derived; done as a push, no
      loading screen) and he channels **Tempest** (39682 normal 30 s, 63114
      veteran 15 s, derived) with interrupt armor 2 normal / 3 veteran
      (reference [AE], [DU]). Interrupted: a Moment of Opportunity (the
      combat rules' MoO) and the fight goes on. Completed: the group is wiped
      (reference: "a wipe if it completes").
    * **Tornadoes**: during every Tempest the Aethros Twisters (31592 /
      34712) sweep the room in lines across the way from the entrance to him
      ("tornadoes in horizontal lines", reference: wiki): one on each of the
      map's nine splines that cross the arena wall to wall (Spline2 10864-10869,
      10900, 11327, 20059, world 382, derived; which unit runs which spline is
      server data no client table or capture names, guess), back and forth.
      An interrupted Tempest takes them away; after the second one they keep
      sweeping until he dies (reference [AE]).
    * **After the second Tempest** he teleports around the room (Air Shift -
      Teleport Random 70570, derived: a 2 s cast) to a random anchor of the
      arena's floor grid (WorldLocation2 28343-29663, world 382, derived), every
      `teleport_ms/0` (guess).
    * Outside Tempest his interrupt armor is infinite (reference [AE]).

  During Tempest lightning strikes random players: Thunderbolt (Aethros) 39730 (its own telegraphs and damage),
  one every `@lightning_ms` (guess; the 2015 notes only say the Normal rate was lowered).
  """
  use BezgelorWorld.Script.Encounter

  require Logger

  alias BezgelorWorld.Script.{Context, Encounter}
  alias BezgelorWorld.Scripts.StormtalonsLair.Voice

  @air_shift 26_621
  @gust %{"normal" => 17_316, "veteran" => 34_707}
  @twister %{"normal" => 31_592, "veteran" => 34_712}
  @tempest %{"normal" => 39_682, "veteran" => 63_114}
  @tempest_ms %{"normal" => 30_000, "veteran" => 15_000}
  @tempest_armor %{"normal" => 2, "veteran" => 3}
  @gusts 3
  @autos [70_404, 70_405]
  # WorldLocation2 28443 (Spell4 45341's teleport, derived).
  @pull_point {-124.8, -38.9, 224.5}
  # The map's splines across the arena (Spline2, world 382, derived).
  @lane_splines [10_864, 10_865, 10_866, 10_867, 10_868, 10_869, 10_900, 11_327, 20_059, 20_060]
  @twister_speed 5.0
  @teleport_random 70_570
  @teleport_cast_ms 2_000
  @teleport_ms 15_000
  @world 382
  @lightning 39_730
  @lightning_ms %{"normal" => 4_000, "veteran" => 2_500}
  @grid 28_343..29_663

  @doc "How often he teleports after the second Tempest (ms, guess)."
  def teleport_ms, do: @teleport_ms

  @doc "The splines the tornadoes sweep."
  def lane_splines, do: @lane_splines

  @doc "Where the group is pulled before Tempest (WorldLocation2 28443)."
  def pull_point, do: @pull_point

  @impl true
  def on_load(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {[{:set_interrupt_armor, :self, -1}] ++ twisters(ctx, false), Map.merge(state(ctx), %{stage: :fight, tempests: 0})}
    end)
  end

  @impl true
  def on_enter_combat(target, ctx) do
    Encounter.chain(super(target, ctx), ctx, fn _ ->
      [{:signal, :map, :aethros_engaged, nil}, Voice.line(:aethros, :introduction)]
    end)
  end

  @impl true
  def on_signal("air_shift", _data, ctx) do
    id = @gust[Encounter.difficulty(ctx)] || @gust["normal"]
    Logger.info("[Script] Aethros: Air Shift, #{@gusts} Gusts of Aethros", zone_id: ctx.world_id)
    Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Aethros", mechanic: "air_shift", outcome: "gusts"})

    {[
       {:cast, :self, @air_shift, :self},
       {:set_flags, :self, %{invulnerable: true, passive: true}},
       {:auto_attack, :self, false},
       {:hold, :self, 120_000},
       {:yell, :self, "Aethros starts to dissipate!"},
       Voice.line(:aethros, :air_shift),
       {:spawn, id, {:around, :self, 15.0}, %{count: @gusts, tag: :gusts, aggro: true}},
       {:signal, :map, :gusts_spawned, nil}
     ], %{state(ctx) | stage: :gusts}}
  end

  def on_signal(:gust_down, _guid, ctx) do
    alive = for g <- Context.spawned(ctx, :gusts), match?(%{alive?: true}, Context.creature(ctx, g)), do: g

    if state(ctx).stage == :gusts and alive == [], do: tempest(ctx), else: :ok
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)

  defp tempest(ctx) do
    difficulty = Encounter.difficulty(ctx)
    ms = @tempest_ms[difficulty]
    Logger.info("[Script] Aethros: Tempest (#{div(ms, 1000)} s, interrupt armor #{@tempest_armor[difficulty]})", zone_id: ctx.world_id)

    {[
       {:signal, :map, :gusts_cleared, nil},
       {:push, {:players_in_range, 150.0}, @pull_point},
       {:set_flags, :self, %{invulnerable: false, passive: false}},
       {:set_interrupt_armor, :self, @tempest_armor[difficulty]},
       {:cast, :self, @tempest[difficulty], :self}
     ] ++
       sweep(ctx) ++
       [
       {:timer, :tempest_end, ms + 300},
       {:timer, :lightning, @lightning_ms[difficulty]},
       # The Gauntlet channel's line: its first, second and third time ("The Storm is almost upon you!",
       # "Soon the Storm will ravage you.", "The power of the Storm is growing.": Gauntlet Channel 75 / 50 / 25).
       Voice.line(:aethros, Enum.at([:gauntlet_75, :gauntlet_50, :gauntlet_25], min(state(ctx).tempests, 2)))
     ], %{state(ctx) | stage: :tempest}}
  end

  @impl true
  def on_interrupted(spell4_ids, ctx) do
    s = state(ctx)

    if s.stage == :tempest and Enum.any?(spell4_ids, &(&1 in Map.values(@tempest))) do
      Logger.info("[Script] Aethros: Tempest interrupted", zone_id: ctx.world_id)
      Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Aethros", mechanic: "tempest", outcome: "interrupted"})
      Encounter.chain(after_tempest(%{ctx | state: s}), ctx, fn _ -> [Voice.line(:aethros, :gauntlet_interrupted)] end)
    else
      :ok
    end
  end

  # The cycle goes on: phase 3 after the first Tempest; phase 5 (twisters,
  # teleports) after the second.
  defp after_tempest(ctx) do
    s = state(ctx)
    tempests = s.tempests + 1
    next = if s.phase in [4, 5], do: 5, else: 3
    ctx = %{ctx | state: %{s | stage: :fight, tempests: tempests}}

    Encounter.chain(Encounter.on_signal(:phase, next, ctx), ctx, fn ctx ->
      base = [{:cancel_timer, :tempest_end}, {:cancel_timer, :lightning}, {:set_interrupt_armor, :self, -1}, {:auto_attack, :self, @autos}]

      # The whirlwinds stay: "Enough! You will not pass. My whirlwinds will shatter you." (Gauntlet Intro);
      # he starts teleporting about. Before that the tornadoes go with the Tempest.
      if next == 5 and not Map.get(state(ctx), :twisters, false),
        do:
          {base ++ [Voice.line(:aethros, :gauntlet_intro), {:timer, :teleport, @teleport_ms}],
           Map.put(state(ctx), :twisters, true)},
        else: base ++ despawn_twisters(ctx) ++ twisters(ctx, true)
    end)
  end

  # One tornado on each lane spline, standing at its first node against one of the two walls (7 start on the north
  # wall, 3 on the south one) from the room's load, before any pull, until a Tempest sets them sweeping; `again` puts them back after a Tempest.
  defp twisters(ctx, again) do
    id = @twister[Encounter.difficulty(ctx)] || @twister["normal"]

    if not again and Enum.any?(ctx.spawned, &match?({{:twister, _}, [_ | _]}, &1)) do
      []
    else
      for {spline, [first | _]} <- lanes(), do: {:spawn, id, first, %{tag: {:twister, spline}}}
    end
  end

  # The Tempest sets them crossing the room, wall to wall and back.
  defp sweep(ctx) do
    standing = twisters(ctx, false)

    standing ++
      for {spline, points} <- lanes(),
          do: {:patrol, {:spawned, {:twister, spline}}, points, speed: @twister_speed, mode: :back_and_forth}
  end

  defp lanes do
    @lane_splines
    |> Enum.map(&{&1, BezgelorWorld.Script.TimedHazard.lane(&1)})
    |> Enum.reject(&match?({_, []}, &1))
  end

  defp despawn_twisters(ctx), do: for({{:twister, _} = tag, _} <- ctx.spawned, do: {:despawn, {:spawned, tag}})

  defp grid do
    for wl <- BezgelorData.Store.get_world_locations_for_world(@world),
        Map.get(wl, :ID, Map.get(wl, :id)) in @grid,
        do: {wl.position0, wl.position1, wl.position2}
  end

  @impl true
  def on_timer(:tempest_end, _data, ctx) do
    if state(ctx).stage == :tempest do
      Logger.info("[Script] Aethros: Tempest completed: the group is blown away", zone_id: ctx.world_id)
      Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Aethros", mechanic: "tempest", outcome: "completed"})
      # Reference: a completed Tempest wipes the group (the spell's own damage is 2.0 coefficient).
      [Voice.line(:aethros, :gauntlet_success), {:hurt, {:players_in_range, 200.0}, 10_000_000, :self}]
    else
      :ok
    end
  end

  # After the second Tempest: Air Shift - Teleport Random, then he stands on a random anchor of the floor grid.
  def on_timer(:teleport, _data, ctx) do
    case state(ctx).stage == :fight and grid() do
      [_ | _] = points -> [{:cast, :self, @teleport_random, :self}, {:timer, :teleport_land, @teleport_cast_ms, Enum.random(points)}]
      _ -> [{:timer, :teleport, @teleport_ms}]
    end
  end

  def on_timer(:teleport_land, point, _ctx),
    do: [{:pose, :self, [{0, point, point}]}, {:settle, :self}, {:timer, :teleport, @teleport_ms}]

  def on_timer(:lightning, _data, ctx) do
    with :tempest <- state(ctx).stage, %{guid: guid} <- Context.random_player(ctx, 150.0) do
      [{:cast, :self, @lightning, guid}, {:timer, :lightning, @lightning_ms[Encounter.difficulty(ctx)]}]
    else
      _ -> :ok
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_evade(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {cleanup(ctx) ++
         [
           {:signal, :map, :aethros_reset, nil},
           {:set_interrupt_armor, :self, -1}
         ] ++ twisters(ctx, true),
       Map.merge(state(ctx), %{stage: :fight, tempests: 0, twisters: false})}
    end)
  end

  @impl true
  def on_death(killer, ctx) do
    Encounter.chain(super(killer, ctx), ctx, fn ctx -> cleanup(ctx) ++ [Voice.line(:aethros, :death)] end)
  end

  # Torrent (36028): "Feel the fury of Aethros."
  @impl true
  def on_cast_completed(36_028, _targets, _ctx), do: [Voice.line(:aethros, :torrent)]
  def on_cast_completed(_spell4_id, _targets, _ctx), do: :ok

  defp cleanup(ctx) do
    [{:despawn, {:spawned, :gusts}}, {:cancel_timer, :tempest_end}, {:cancel_timer, :lightning}, {:cancel_timer, :teleport}, {:cancel_timer, :teleport_land}] ++
      despawn_twisters(ctx)
  end
end

defmodule BezgelorWorld.Scripts.StormtalonsLair.Gust do
  @moduledoc "Gust of Aethros (Creature2 17316 / 34707): its death tells Aethros."
  use BezgelorWorld.Script, creature: [17_316, 34_707]

  @aethros [17_166, 32_703]

  @impl true
  def on_death(_killer, ctx), do: for(id <- @aethros, do: {:signal, {:creature_id, id}, :gust_down, ctx.owner})
end

defmodule BezgelorWorld.Scripts.StormtalonsLair.Twister do
  @moduledoc """
  Aethros Twister (Creature2 31592 / 34712): can't be hurt, doesn't fight, sweeps its spline
  (Aethros's script) with its own spell on: Twister 39649 (derived), a 45 s channel that pulses
  every 0.5 s and, through its Proxy effect, casts Twister - Proxy 39648 on the players in its
  4 m circle (TelegraphDamage 2592: the circle the players see): damage and a forced move.
  Recast when the channel runs out. Being caught loses Tornado Chasing (844, the map script).
  """
  use BezgelorWorld.Script, creature: [31_592, 34_712]

  @twister 39_649
  @channel_ms 45_000

  @impl true
  def on_load(_ctx) do
    {[{:set_flags, :self, %{invulnerable: true, passive: true}}, {:auto_attack, :self, false},
      {:cast, :self, @twister, :self}, {:timer, :recast, @channel_ms}], %{}}
  end

  @impl true
  def on_timer(:recast, _data, _ctx), do: [{:cast, :self, @twister, :self}, {:timer, :recast, @channel_ms}]
  def on_timer(_name, _data, _ctx), do: :ok
end
