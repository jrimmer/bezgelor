defmodule BezgelorWorld.Scripts.Skullcano.Mordechai do
  @moduledoc """
  Mordechai Redmoon (objective 324; Creature2 24489 / 24895): the encounter block in
  `skullcano.json` (three laser phases and three boss phases, the boss rotation)
  plus the Terraformer. Research: `docs/dungeons/skullcano.md`,
  `docs/research/2026-10-12-skullcano.md`.

    * **The lasers** (`laser_start` / `laser_stop`, sent by the laser phases'
      `on_enter`): the client has no rotating telegraph, so each beam is a Molten
      Torrent (Spell4 39391, veteran 63328: a 7 m x 175 m cross, 4 s cast, then the
      channel) cast by an invisible unit that stands on the Terraformer and faces
      the next angle; a new one every step (2.0 s, 1.6 s, 1.2 s over the three phases: "faster
      each time"), turning 22.5 degrees each and alternating the direction per phase,
      each gone 5.5 s after it appears. The unit has the boss's damage scale. The lava pit in the
      middle (6 m round the Terraformer) kills whoever stands in it while the lasers run.
    * **The turrets**: where a Turret Grenade lands (Spell4 39492 -> 39493, "Damage/Summon Proxy") a Redmoon
      Chaingun (Creature2 26236 normal / 26238 veteran, tagged e324, RangedDPS; `Scripts.Skullcano.Chaingun`)
      stays and fires Blast (39564, "e324 - Mordechai - Turret - Auto-Attack") at the nearest player in range;
      it can be killed and goes when he leaves for the next laser phase ("Mordechai throws out a turret to the
      targeted zone. Mordechai's cast can be interrupted, but the turrets cannot be once they are placed. These
      turrets' energy orb bullets do damage", https://wildstaronline-archive.fandom.com/wiki/Skullcano; the
      chaingun as that turret, its range, rate and lifetime are a guess).
    * **The overcharge** (the "Overcharge" ability, a text and 6 s later): whoever faces the
      Terraformer (within 80 degrees of looking at it) is blinded (Seared Eyes 63397, Blind
      and Vulnerability 5 s) and loses challenge 944 "Like Starin' at the Sun"; if Mordechai
      faces it he is blinded and stands still 5 s (Seared Eyes on himself: the Moment of
      Opportunity). An overload that did not blind him loses 944 as well. Everyone takes a
      tenth of their health from the blast (Combustion 39501's own 1.65 coefficient is much
      more: designed, a flat tenth). The facing is the entity's yaw against the angle to the
      Terraformer, the client's yaw convention is assumed (open question for the client).

  Signals to the map: `boss_engaged` / `boss_reset` / `boss_down`, `blinded`, `overload_missed`.
  """
  use BezgelorWorld.Script.Encounter

  require Logger

  alias BezgelorWorld.Script.{Context, Encounter}
  alias BezgelorCore.Telegraph

  @hazard 56_572
  @chaingun %{"normal" => 26_236, "veteran" => 26_238}
  # the grenade's 1 s cast and 1.5 s channel, then the turret stands
  @turret_land_ms 2_500
  @turret_tags 8
  @hostile 691
  @torrent %{"normal" => 39_391, "veteran" => 63_328}
  @beam_ms 5_500
  @beam_turn :math.pi() / 8
  @pit_radius 6.0
  @warning_ms 6_000
  @facing_limit :math.pi() * 80 / 180
  @seared_eyes 63_397
  @stand_ms 5_000
  @blast_share 0.10
  @warn_text 323_047
  @boom_text 323_156

  @doc "The Terraformer's place: the arena centre (`skullcano.json` spawn `sk-terraformer`)."
  def terraformer_position do
    case BezgelorData.Instances.for_world(1263) do
      %{"spawns" => spawns} ->
        Enum.find_value(spawns, fn
          %{"id" => "sk-terraformer", "position" => [x, y, z]} -> {x / 1, y / 1, z / 1}
          _ -> nil
        end)

      _ ->
        nil
    end
  end

  @impl true
  def on_load(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {[], Map.merge(state(ctx), %{laser: nil, beams: 0, overcharge: false, direction: 1, lasers_done: 0})}
    end)
  end

  @impl true
  def on_signal("laser_start", data, ctx) do
    s = state(ctx)
    ms = data["ms"] || 20_000
    step = data["step"] || 2_000
    dir = if rem(s.lasers_done, 2) == 0, do: 1, else: -1
    Logger.info("[Script] Mordechai: laser phase #{s.lasers_done + 1} (#{ms} ms, a beam every #{step} ms)", zone_id: ctx.world_id)
    Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Mordechai Redmoon", mechanic: "laser_phase", outcome: "#{s.lasers_done + 1}"})

    # (he "leaves": no swings while the lasers run; a hold would stop his casts as well)
    {[{:auto_attack, :self, false}, {:timer, :beam, 600}, {:timer, :laser_over, ms}] ++ turrets_off(),
     %{s | laser: %{ends: now(ctx) + ms, step: step, angle: 0.0}, direction: dir, lasers_done: s.lasers_done + 1}}
  end

  def on_signal("laser_stop", _data, ctx), do: {[{:auto_attack, :self, args(ctx).auto_attack} | laser_off()], %{state(ctx) | laser: nil}}
  def on_signal(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_timer(:beam, _data, ctx) do
    s = state(ctx)

    case {s.laser, terraformer_position()} do
      {%{ends: ends, step: step, angle: angle} = laser, {_, _, _} = center} ->
        if now(ctx) >= ends do
          :ok
        else
          tag = :"beam_#{s.beams}"
          level = if Encounter.difficulty(ctx) == "veteran", do: 50, else: 35

          scale =
            case args(ctx).tuning[Encounter.difficulty(ctx)] do
              %{damage_scale: x} when is_number(x) -> [{:set_damage_scale, {:spawned, tag}, x}]
              _ -> []
            end

          actions =
            [
              {:spawn, @hazard, center, %{tag: tag, yaw: angle, level: level, faction: @hostile}},
              {:set_flags, {:spawned, tag}, %{passive: true, stationary: true, invulnerable: true}},
              {:auto_attack, {:spawned, tag}, false}
            ] ++
              scale ++
              [
                {:cast, {:spawned, tag}, @torrent[Encounter.difficulty(ctx)], {:spawned, tag}},
                {:timer, {:beam_gone, tag}, @beam_ms},
                {:timer, :beam, step}
              ] ++ pit(ctx, center)

          {actions, %{s | laser: %{laser | angle: angle + s.direction * @beam_turn}, beams: s.beams + 1}}
        end

      _ ->
        :ok
    end
  end

  def on_timer({:beam_gone, tag}, _data, _ctx), do: [{:despawn, {:spawned, tag}}]
  def on_timer(:laser_over, _data, ctx), do: {[{:cancel_timer, :beam}], %{state(ctx) | laser: nil}}

  # The overcharge: the ability only warns, the timer decides.
  def on_timer({:ability, index} = name, data, ctx) do
    ability = Enum.at(args(ctx).abilities, index)
    result = super(name, data, ctx)

    cond do
      ability && ability.name == "Turret Grenade" ->
        landings = for {:spawn, @hazard, position, _opts} <- result_actions(result), do: {:timer, {:turret, position}, @turret_land_ms}
        Encounter.chain(result, ctx, fn _ctx -> landings end)

      true ->
        overcharge_warning(ability, result, ctx)
    end
  end

  def on_timer({:turret, position}, _data, ctx) do
    s = state(ctx)
    n = Map.get(s, :turrets, 0)
    tag = :"turret_#{rem(n, @turret_tags)}"
    level = if veteran?(ctx), do: 50, else: 35
    difficulty = if veteran?(ctx), do: "veteran", else: "normal"

    {[
       {:despawn, {:spawned, tag}},
       {:spawn, @chaingun[difficulty], position, %{tag: tag, level: level, faction: @hostile}}
     ], Map.put(s, :turrets, n + 1)}
  end

  def on_timer(:overcharge, _data, ctx) do
    s = state(ctx)
    laser = s.laser

    case {owner(ctx), terraformer_position()} do
      {%{alive?: true} = boss, {_, _, _} = center} when is_nil(laser) ->
        {actions, outcome} = overload(ctx, boss, center)
        Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Mordechai Redmoon", mechanic: "overcharge", outcome: outcome})
        {[{:yell, :self, {:text_id, @boom_text}} | actions], %{s | overcharge: false}}

      _ ->
        {[], %{s | overcharge: false}}
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  # Who faces the Terraformer when it goes off.
  defp overload(ctx, boss, center) do
    players = Enum.filter(Context.players(ctx), & &1.alive?)
    blinded = Enum.filter(players, &facing?(&1, center))
    boss_blind? = facing?(boss, center)

    hurt = for p <- players, p.max_health, do: {:hurt, p.guid, max(trunc(p.max_health * @blast_share), 1), ctx.owner}
    blind = for p <- blinded, do: {:apply_aura, p.guid, @seared_eyes}

    boss_actions =
      if boss_blind?,
        do: [{:cast, :self, @seared_eyes, :self}, {:hold, :self, @stand_ms}],
        else: [{:signal, :map, "overload_missed", %{"boss" => "mordechai"}}]

    signals = if blinded == [], do: [], else: [{:signal, :map, "blinded", %{"players" => Enum.map(blinded, & &1.guid)}}]

    Logger.info("[Script] Mordechai's overcharge: #{length(blinded)} player(s) blinded, he #{if boss_blind?, do: "is", else: "is not"} blinded", zone_id: ctx.world_id)
    {hurt ++ blind ++ boss_actions ++ signals, "players_blinded_#{length(blinded)}_boss_#{boss_blind?}"}
  end

  # Whether a unit faces `point` (its yaw within 80 degrees of the direction to it).
  defp facing?(%{position: position, rotation: {yaw, _, _}}, point) when is_number(yaw) do
    want = Telegraph.angle_to(position, point)
    diff = abs(yaw - want)
    diff = if diff > :math.pi(), do: 2 * :math.pi() - diff, else: diff
    diff <= @facing_limit
  end

  defp facing?(_unit, _point), do: false

  # The lava pit: whoever stands in the middle while the lasers run.
  defp pit(ctx, center) do
    for p <- Context.players_in_range(ctx, center, @pit_radius), p.alive?, do: {:hurt, p.guid, 100_000_000, ctx.owner}
  end

  defp overcharge_warning(ability, result, ctx) do
    if ability && ability.name == "Overcharge" && not state(ctx).overcharge do
      Encounter.chain(result, ctx, fn ctx ->
        {[{:yell, :self, {:text_id, @warn_text}}, {:timer, :overcharge, @warning_ms}], %{state(ctx) | overcharge: true}}
      end)
    else
      result
    end
  end

  defp result_actions({actions, _state}) when is_list(actions), do: actions
  defp result_actions(actions) when is_list(actions), do: actions
  defp result_actions(_), do: []

  defp turrets_off, do: for(k <- 0..(@turret_tags - 1), do: {:despawn, {:spawned, :"turret_#{k}"}})

  # The fight's difficulty: the spec's (the veteran creature's block), else the instance's.
  defp veteran?(ctx), do: (Map.get(args(ctx), :difficulty) || Encounter.difficulty(ctx)) == "veteran"

  defp laser_off, do: [{:cancel_timer, :beam}, {:cancel_timer, :laser_over}] ++ for(k <- 0..40, do: {:despawn, {:spawned, :"beam_#{k}"}})

  @impl true
  def on_evade(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx -> {laser_off() ++ turrets_off(), reset(state(ctx))} end)
  end

  @impl true
  def on_death(killer, ctx) do
    Encounter.chain(super(killer, ctx), ctx, fn ctx -> {laser_off() ++ turrets_off(), reset(state(ctx))} end)
  end

  defp reset(s), do: %{s | laser: nil, beams: 0, overcharge: false, direction: 1, lasers_done: 0}
end

defmodule BezgelorWorld.Scripts.Skullcano.Chaingun do
  @moduledoc """
  A Redmoon Chaingun (Creature2 26236 / 26238), the turret a Turret Grenade leaves: it stands where it landed and
  fires Blast (Spell4 39564, "e324 - Mordechai - Turret - Auto-Attack") at the nearest living player within 30 m
  every 2 s (range and rate a guess); it can be killed.
  """
  use BezgelorWorld.Script, creature: [26_236, 26_238]

  alias BezgelorWorld.Script.Context

  @blast 39_564
  @range 30.0
  @every_ms 2_000

  @impl true
  def on_load(_ctx), do: {[{:set_flags, :self, %{stationary: true}}, {:auto_attack, :self, false}, {:timer, :fire, @every_ms}], %{}}

  @impl true
  def on_timer(:fire, _data, ctx) do
    case {Context.owner(ctx), ctx} do
      {%{position: at, alive?: true}, ctx} ->
        target =
          ctx
          |> Context.players_in_range(at, @range)
          |> Enum.filter(& &1.alive?)
          |> Enum.min_by(&Context.distance(&1.position, at), fn -> nil end)

        fire = if target, do: [{:cast, :self, @blast, target.guid}], else: []
        fire ++ [{:timer, :fire, @every_ms}]

      _ ->
        :ok
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok
end
