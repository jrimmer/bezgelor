defmodule BezgelorWorld.Scripts.StormtalonsLair.Stormtalon do
  @moduledoc """
  Stormtalon (objective 314; Creature2 17163 / 33406): the encounter block in
  `stormtalons-lair.json` plus Static Wave, Static Charge and the Eye of the
  Storm. Research: `docs/dungeons/stormtalons-lair.md`.

    * **Main kit**: Swipe and Chomp (39579 / 39580, his auto-attacks),
      Lightning Strike on a player other than the tank (40647 -> 39596).
    * **Static Charge** (39613 normal / 63127 veteran) stacks on him with each
      cast; at 5 he casts Lightning Storm (39825 -> pools 39826) at a player and
      the stacks go (derived: 39825 SpellForceRemove 39613; reference [ST]).
    * **Static Wave, twice above 50%** (thresholds in the JSON, from [DU]): Thunder
      Call (39633: knockback, stun, knockdown), then Static Wave (39681, a 10 s
      cast whose ring closes in, derived) with interrupt armor 2 normal / 4
      veteran: 3 / 5 interrupts (reference [ST], [DU]; Spell4 40016 "Sets
      Interrupt Armor to 3 for 16 seconds" gives 3 / 5, read as the interrupts
      needed, docs/design/designed-values.md). Interrupted: a Moment of
      Opportunity. Completed: the explosion
      (40014, a 70 m PBAE, derived) wipes the group (reference [ST]).
    * **Eye of the Storm at 50%** ([ST]; 55/30/5% veteran per [DU]): he stops
      auto-attacking; Lightning Rod (39793) marks a player: everyone more than
      14 m from them takes damage (39796, ring 14-100 m around the target,
      derived) while strikes chase the rod (39891).
    * Outside Static Wave his interrupt armor is infinite (reference [ST]).
    * Since update 1.0.9 he walks to the arena's centre before Thunder Call and Static Wave.
    * His voiced lines (`StormtalonsLair.Voice`): Static Wave start / success / interrupted, Lightning Rod,
      Lightning Storm, death.

  Script state for the simulator: `rod_target` (the player the Lightning Rod
  marks), `wave` (a Static Wave is being cast).
  """
  use BezgelorWorld.Script.Encounter

  require Logger

  alias BezgelorWorld.Script.Encounter
  alias BezgelorWorld.Scripts.StormtalonsLair.Voice

  @thunder_call 39_633
  @thunder_call_eye 39_800
  @static_wave 39_681
  @static_wave_explosion 40_014
  @static_wave_ms 10_000
  @thunder_call_ms 2_600
  @wave_armor %{"normal" => 2, "veteran" => 4}
  @static_charge [39_613, 63_127]
  @lightning_storm 39_825
  @lightning_rod 39_793
  @rod_ms 15_000
  @stacks_for_storm 5
  # The arena's centre (WorldLocation2 12736, the arena volume's own point): since update 1.0.9 he goes there
  # before Thunder Call and Static Wave. How long the walk is given is designed.
  @centre {54.267151, -11.571093, 257.232056}
  @walk_ms 3_000

  @impl true
  def on_load(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {[{:set_interrupt_armor, :self, -1}, birth(ctx.owner)], Map.merge(state(ctx), %{stacks: 0, wave: false, rod_target: nil, eye: false})}
    end)
  end

  # His birth (he is spawned at his summoning): VisualEffect 18223 on him, the birth animations (ModelSequence
  # 6000, 6072, 6018; 11 s) and Play_Stormtalon_Birth_Spell; no spell carries it.
  defp birth(guid) do
    effect = %{effect_id: Bitwise.band(:erlang.unique_integer([:positive]), 0x7FFFFFFF), unit_id: guid, visual_effect_id: 18_223}
    {:packet, :players, %BezgelorProtocol.Packets.World.ServerSpellVisualListAdd{effects: [effect]}}
  end

  # Phase entries from the JSON: "static_wave" (twice), "eye_of_the_storm".
  @impl true
  def on_signal("static_wave", _data, ctx) do
    Logger.info("[Script] Stormtalon: Static Wave", zone_id: ctx.world_id)
    # He walks to the arena's centre first (update 1.0.9), then Thunder Call.
    {[{:move_to, :self, @centre}, {:timer, :thunder_call, @walk_ms}], %{state(ctx) | wave: :walking}}
  end

  def on_signal("eye_of_the_storm", _data, ctx) do
    Logger.info("[Script] Stormtalon: Eye of the Storm", zone_id: ctx.world_id)
    Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Stormtalon", mechanic: "eye_of_the_storm", outcome: "started"})
    {[{:auto_attack, :self, false}, {:move_to, :self, @centre}, {:timer, :thunder_call_eye, @walk_ms}], %{state(ctx) | eye: true}}
  end

  def on_signal(name, data, ctx), do: super(name, data, ctx)

  # At the centre: Thunder Call proxies Static Wave itself (Spell4 39633 -> 39681, derived): the window opens
  # when it executes (on_spell_hit), or after @thunder_call_ms if it didn't (then the wave is cast directly).
  @impl true
  def on_timer(:thunder_call, _data, ctx) do
    if state(ctx).wave == :walking,
      do: {[{:cast, :self, @thunder_call, :self}, {:timer, :wave_start, @thunder_call_ms}], %{state(ctx) | wave: :calling}},
      else: :ok
  end

  def on_timer(:thunder_call_eye, _data, ctx),
    do: if(state(ctx).eye, do: [{:cast, :self, @thunder_call_eye, :self}], else: :ok)

  def on_timer(:wave_start, _data, ctx) do
    if state(ctx).wave == :calling,
      do: {[{:cast, :self, @static_wave, :self}, Voice.line(:stormtalon, :static_wave_start) | wave_window(ctx)], %{state(ctx) | wave: true}},
      else: :ok
  end

  def on_timer(:wave_end, _data, ctx) do
    if state(ctx).wave == true do
      Logger.info("[Script] Stormtalon: Static Wave completed: the explosion", zone_id: ctx.world_id)
      Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Stormtalon", mechanic: "static_wave", outcome: "completed"})

      # Reference: a completed Static Wave wipes the group (40014's own coefficient is 4.0 normal).
      {[
         {:set_interrupt_armor, :self, -1},
         Voice.line(:stormtalon, :static_wave_success),
         {:cast, :self, @static_wave_explosion, :self},
         {:hurt, {:players_in_range, 70.0}, 10_000_000, :self}
       ], %{state(ctx) | wave: false}}
    else
      :ok
    end
  end

  def on_timer(:rod_over, _data, ctx), do: {[], %{state(ctx) | rod_target: nil}}

  def on_timer(name, data, ctx), do: super(name, data, ctx)

  @impl true
  def on_interrupted(spell4_ids, ctx) do
    if state(ctx).wave == true and @static_wave in spell4_ids do
      Logger.info("[Script] Stormtalon: Static Wave interrupted", zone_id: ctx.world_id)
      Bezgelor.Events.emit(:encounter_mechanic, %{character_id: nil, name: "Stormtalon", mechanic: "static_wave", outcome: "interrupted"})
      {[{:cancel_timer, :wave_end}, {:set_interrupt_armor, :self, -1}, Voice.line(:stormtalon, :static_wave_interrupted)],
       %{state(ctx) | wave: false}}
    else
      :ok
    end
  end

  # Static Wave's interrupt window: its interrupt armor, and the explosion if it runs out.
  defp wave_window(ctx),
    do: [{:set_interrupt_armor, :self, @wave_armor[Encounter.difficulty(ctx)]}, {:timer, :wave_end, @static_wave_ms + 300}]

  # Thunder Call executed (its Static Wave starts); Static Charge stacks;
  # Lightning Rod's target (for the group to stack on).
  @impl true
  def on_spell_hit(spell4_id, hit, ctx) do
    s = state(ctx)

    cond do
      spell4_id == @thunder_call and s.wave == :calling ->
        {[{:cancel_timer, :wave_start}, Voice.line(:stormtalon, :static_wave_start) | wave_window(ctx)], %{s | wave: true}}

      spell4_id in @static_charge and s.stacks + 1 >= @stacks_for_storm ->
        {[{:cast, :self, @lightning_storm, Encounter.resolve_target(:random_player, ctx)}, Voice.line(:stormtalon, :lightning_storm)],
         %{s | stacks: 0}}

      spell4_id in @static_charge ->
        {[], %{s | stacks: s.stacks + 1}}

      spell4_id == @lightning_rod ->
        target = Enum.find(hit, &(&1 != ctx.owner))
        {[{:timer, :rod_over, @rod_ms}, Voice.line(:stormtalon, :lightning_rod)], %{s | rod_target: target}}

      true ->
        :ok
    end
  end

  @impl true
  def on_evade(ctx) do
    Encounter.chain(super(ctx), ctx, fn ctx ->
      {[{:set_interrupt_armor, :self, -1}, {:cancel_timer, :thunder_call}, {:cancel_timer, :thunder_call_eye}],
       Map.merge(state(ctx), %{stacks: 0, wave: false, rod_target: nil, eye: false})}
    end)
  end

  @impl true
  def on_death(killer, ctx),
    do: Encounter.chain(super(killer, ctx), ctx, fn _ -> [Voice.line(:stormtalon, :death)] end)
end

defmodule BezgelorWorld.Scripts.StormtalonsLair.ArenaTrigger do
  @moduledoc """
  The incubator arena's volume (objective 540: WorldLocation2 12736, radius 25,
  derived), on the "Invis Unit for Facility" (Creature2 36707) at its centre: a
  player entering tells the map script, which summons Stormtalon once Aethros
  is dead.
  """
  use BezgelorWorld.Script, creature: [36_707], range: 25.0

  @impl true
  def on_load(_ctx) do
    {[{:set_flags, :self, %{invulnerable: true, passive: true, stationary: true}}, {:auto_attack, :self, false}], %{}}
  end

  @impl true
  def on_enter_range(player, _ctx), do: [{:signal, :map, :arena_entered, player.guid}]
end
