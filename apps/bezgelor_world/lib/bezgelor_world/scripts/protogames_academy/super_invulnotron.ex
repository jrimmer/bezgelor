defmodule BezgelorWorld.Scripts.ProtogamesAcademy.SuperInvulnotron do
  @moduledoc """
  Super-Invulnotron (objective 4499; Creature2 68096 / 71209): the encounter block in
  `protogames-academy.json` (Smash and Pound, Blast, Kinetic Lance on veteran) plus the Super ProtoShield.
  Research: `docs/dungeons/protogames-academy.md`, `docs/research/2026-10-12-protogames-academy.md`.

  No walkthrough covers him; the client's spells name a shield (77001 Super ProtoShield, immune), three waves of
  "3 Bots" (79077 / 77136 / 77137), a tower signal (78985) and a pillar explosion (77139) that gives him a Moment
  of Opportunity (77002). How they fit together is ours (guess):

    * he is shielded (untouchable) from the pull; with the shield comes a wave of three Botherbots
      (68101) and an Energized Generator (68062) in the arena;
    * destroying the generator shatters the shield: the pillar's explosion gives him the Moment of
      Opportunity (10 s Vulnerability); 14 s later the shield and the next wave return.

  `Scripts.ProtogamesAcademy.Generator` tells him when the generator dies. Signals to the map script:
  `boss_engaged` / `boss_reset` / `boss_down` (the JSON's) and `shield_broken`.
  """
  use BezgelorWorld.Script.Encounter

  alias BezgelorWorld.Script.{Context, Encounter}

  @moo 77_002
  @generators [68_062]
  # The generator's own faction (Creature2 68062: 1230 "Friendly to Players") makes it a unit players can't hit,
  # so the shield never broke and the boss stopped taking damage (player report). It comes in the encounter's
  # faction (1322 "Protogames Aggressive") so the group can destroy it (designed).
  @generator_faction 1322

  @impl true
  def on_load(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[], Map.merge(state(ctx), %{shield: false, wave: 0})} end)

  @impl true
  def on_enter_combat(target, ctx) do
    Encounter.chain(super(target, ctx), ctx, fn ctx ->
      {[{:timer, :wave, args(ctx).extra["first_ms"] || 3_000}], state(ctx)}
    end)
  end

  @impl true
  def on_timer(:wave, _data, ctx) do
    s = state(ctx)
    extra = args(ctx).extra

    cond do
      s.phase == nil or s.shield ->
        :ok

      true ->
        level = (Context.owner(ctx) || %{})[:level]
        opts = fn base -> base ++ if(level, do: [level: level], else: []) end

        {[
           {:set_flags, :self, %{invulnerable: true}},
           {:spawn, hd(@generators), {:around, :self, extra["generator_radius"] || 14.0}, opts.(tag: "generators", count: 1, faction: @generator_faction)},
           {:spawn, bot(ctx), {:around, :self, 14.0}, opts.(tag: "bots", count: 3, faction: 1322, aggro: true)}
         ], %{s | shield: true, wave: s.wave + 1}}
    end
  end

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  # The generator was destroyed: the shield shatters.
  @impl true
  def on_signal(:generator_down, _data, ctx) do
    s = state(ctx)

    if s.shield and s.phase != nil do
      Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: args(ctx).name, mechanic: "shield", outcome: "broken"})

      {[
         {:set_flags, :self, %{invulnerable: false}},
         {:cast, :self, @moo, :self},
         {:signal, :map, "shield_broken", %{"boss" => "super_invulnotron"}},
         {:timer, :wave, args(ctx).extra["cycle_ms"] || 14_000}
       ], %{s | shield: false}}
    else
      :ok
    end
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_evade(ctx), do: Encounter.chain(super(ctx), ctx, fn ctx -> {[{:despawn, {:spawned, "generators"}}, {:despawn, {:spawned, "bots"}}], %{state(ctx) | shield: false, wave: 0}} end)

  @impl true
  def on_death(killer, ctx), do: Encounter.chain(super(killer, ctx), ctx, fn ctx -> {[], %{state(ctx) | shield: false}} end)

  defp bot(ctx), do: if(Encounter.difficulty(ctx) == "veteran", do: 71_213, else: 68_101)
end

defmodule BezgelorWorld.Scripts.ProtogamesAcademy.Generator do
  @moduledoc "An Energized Generator (68062), Super-Invulnotron's pillar: its destruction shatters his shield (`Scripts.ProtogamesAcademy.SuperInvulnotron`)."
  use BezgelorWorld.Script, creature: 68_062

  @boss [68_096, 71_209]

  @impl true
  def on_death(_killer, _ctx), do: for(id <- @boss, do: {:signal, {:creature_id, id}, :generator_down, nil})
end
