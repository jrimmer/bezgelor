defmodule BezgelorWorld.Zone.Pets do
  @moduledoc """
  Class pets: the Engineer's bots (Artillerybot, Bruiser Bot) and the Esper's
  Geist, summoned by a SummonPet effect (Spell4Effects type 98,
  `BezgelorWorld.Spell.AuraEffects`). NexusForever has the packet models
  (ServerPetSpawned, ServerPetDespawned, PetEntityModel) and no pet code; the
  rest is designed:

    * **Summon:** the effect's dataBits00 is the pet's Creature2 (Artillerybot
      42683, Geist 32944). It appears 2 m behind its owner as an entity of
      type Pet (24) naming the owner, on the owner's faction and level, and
      the owner gets ServerPetSpawned (the pet frame). A pet with a duration
      (the Geist's 15 s, durationTime) goes when it runs out; one without
      (flag 0x2, the bots) stays until dismissed. Summoning the same spell
      again replaces its pet, except the pets of the same cast: Spectral
      Swarm (55666) has three Proxy rows that each cast its summon (55674),
      and its tooltip manifests three Phantoms ("All 3 Spectral Swarms",
      patch notes 2014-07-01). Each pet has a place, the first one none of
      the owner's other pets holds (of any spell: the Artillerybot and the
      Bruiser Bot are two spells): place 0 is 2 m straight behind the owner,
      the next ones alternately to one side and the other of it (designed:
      1.5 m apart, 2.5 m for the bots). A pet arrives facing its owner's way.
      Engineer bots replace by base ability across ranks and have a limit of two
      active bots.
    * **AI** (`Zone.CreatureCombat.pet_tick/4`, every creature tick): attack
      the owner's target when it is a living creature hostile to the owner,
      with the pet's auto-attack (`pet_attack/1`, else its model's, as
      creatures), with its owner's power (`with_owner_power/2`), turned to
      face its target; the pets of one cast take turns to swing
      (`swing_phase/2`). Otherwise follow the owner, staying within 5 m of
      its place beside the owner's line (two on one point walked one path,
      merged); Go To sends each bot to its place beside the point.
    * **Threat and credit:** the pet's damage counts as its owner's (the
      creature fights the owner, the owner gets the kill), so creature AI
      never has to target a pet.
    * **Bot bars:** while the owner has a lasting fighting pet (the bots: no duration, not
      passive), its client shows, as retail sent them (ServerShowActionBar, unit the pet):
      ActionBarShortcutSet 299 in the pet bar slot (1: the pet commands 0, 1, 2 and "Go To
      Location" 41693) and set 499 in slot 2 for the first bot, set 499 in slot 3 for the
      second. On a summon the bars come first, then ServerPetStanceChanged (Assist), then
      ServerPetSpawned (all five stances valid). When the last bot goes, slots 2 and 3 are
      hidden (set 0, unit 0) before ServerPetDespawned, slot 1 after.
    * **Orders** (the bots only), from the bot bar and `Pet_SetStance`:
        * A pet bar button (ClientPetCommand for a type 11 shortcut, ClientPetBarCommand
          0x0073 for type 12) carries its bar's slot and its index; the command is that
          button's objectId: 0 "attack your target foe": the bots attack the owner's target
          until it dies, whatever their stance; 1 "stop their current actions and return to
          you": the order, the held spot and the owner's current target are dropped (they
          take it again when the owner picks another); 2 Dismiss (the client's
          GetPetDismissCommand looks for a pet's type 11 objectId 2 button): from slot 2 or 3
          only that bar's bot goes, from slot 1 every bot. The client names the three itself
          (texts 229250, 232141 and 232142, "Bot Command (Despawn)"; any other is "Unknown pet
          command").
        * Go To Location (41693, NPCForceAIMovement): they go to its ground point and hold it.
        * ClientPetSetStance, answered with ServerPetStanceChanged (a stance is one bit, see
          `@stances`), as the client's Pet Command spells describe them: Assist (the default)
          attacks the owner's target, else a foe in combat with the owner (30 m); Stay holds
          the spot where it was given and fights nothing; Passive ("Follow") follows and
          fights nothing (retail pets in it cast no attack of their own); Defensive attacks
          the foes attacking the owner (30 m); Aggressive the owner's target, else any foe
          in range. The ranges (30 m, 15 m) are designed.
    * **Gone:** with its owner's death, when the owner leaves the zone, by the
      Despawn order and by GM action (`dismiss_all/2`). The owner's client is told
      (ServerPetDespawned) and, with the last pet of its cast, loses the summon's
      listed effect (ServerSpellBuffRemove), which it counts the pet active by. A bot also goes when
      its summon is removed from the active action set or lost from the ability book.

  Pets live in `Zone.Creatures` (spawn definition `:pet`); the owner's player
  info lists them (`:pets`, `%{guid => %{spell4_id, expires_at}}`).
  """

  require Logger

  alias BezgelorCore.Entity
  alias BezgelorData.Store
  alias BezgelorProtocol.{AbilityPackets, Connection, CreatureView, PacketWriter}

  alias BezgelorProtocol.Packets.World.{
    ServerPetDespawned,
    ServerPetSpawned,
    ServerPetStanceChanged,
    ServerSpellBuffRemove
  }

  alias BezgelorWorld.{CreatureViewers, Faction}
  alias BezgelorWorld.Zone.{CreatureCombat, Creatures, PlayerAuras}

  @view_range 200.0
  # The pet bars while the owner has a bot, as retail sent them to an Engineer (ServerShowActionBar,
  # unit the pet): ShortcutSet 1 (PrimaryPetBar) set 299 (pet commands 0, 1, 2 and Go To Location
  # 41693) and ShortcutSet 2 set 499 (one pet command) for the first bot, ShortcutSet 3 set 499 for
  # the second. Hidden with set 0 and unit 0: slots 2 and 3 before the ServerPetDespawned, slot 1 after.
  @bot_bar 299
  @bot_command_bar 499
  # The stances as the messages carry them: bit n is GameLib.CodeEnumPetStance n. Lua's
  # Pet_SetStance / Pet_GetStance number them as the stock bot UI's stance menu does
  # (ClassResources: 1 Aggro, 2 Defend, 3 Passive, 4 Assist, 5 Stay), so Pet_SetStance(0, 1)
  # sends 16 and a pet spawned with 0 reads back as Assist.
  @assist 1
  @stay 2
  @passive 4
  @defensive 8
  @aggressive 16
  @stances [@aggressive, @assist, @defensive, @passive, @stay]
  @defend_range 30.0
  @aggro_range 15.0
  @behind 2.0
  # Designed: the pets of one cast stand this far apart, side by side; the bots, which are
  # bigger and may be two of different spells, further.
  @spread 1.5
  @bot_limiter 56_487
  @bot_count_prerequisite 23_199
  @bot_limit 2

  @doc "The aura whose stacks limit active Engineer bots."
  def bot_limiter, do: @bot_limiter

  @doc "How many live pets of this owner count toward the Engineer bot limit?"
  def live_bot_count(state, owner), do: length(live_bot_families(state, owner))

  @doc "One summon family per live Engineer bot, for checking replacements."
  def live_bot_families(state, owner) do
    pets = get_in(state.player_info, [owner, :pets]) || %{}

    for {guid, %{counts_as_bot?: true, spell4_id: spell4_id}} <- pets,
        %{entity: %{health: health}} = creature <- [state.zone_creatures.creatures[guid]],
        is_number(health) and health > 0 and creature[:despawned] != true,
        do: bot_family(spell4_id)
  end

  @doc "For the bot count prerequisite, count only live bots not being replaced."
  def cast_prerequisite_unit(%{live_bot_families: families} = unit, @bot_count_prerequisite, spell4_id) do
    if bot_summon?(spell4_id) do
      put_in(unit.aura_stacks[@bot_limiter], other_bot_count(families, bot_family(spell4_id)))
    else
      unit
    end
  end

  def cast_prerequisite_unit(unit, _prerequisite, _spell4_id), do: unit

  defp bot_family(spell4_id), do: AbilityPackets.spell4_base(spell4_id) || {:spell4, spell4_id}

  defp other_bot_count(families, replacing_family), do: Enum.count(families, &(&1 != replacing_family))

  defp replaces_pet?(pet, spell4_id, nil, cast_root),
    do: pet.spell4_id == spell4_id and not sibling?(pet, cast_root)

  defp replaces_pet?(pet, spell4_id, family, _cast_root) do
    pet.spell4_id == spell4_id or
      (pet[:counts_as_bot?] == true and bot_family(pet.spell4_id) == family)
  end

  # Each rank of the four Engineer summons proxies the limiter on its owner.
  defp bot_summon?(spell4_id) do
    spell4_id > 0 and
      Enum.any?(Store.get_spell4_effects(spell4_id), fn
        %{effectType: 26, dataBits00: @bot_limiter} -> true
        _ -> false
      end)
  end
  @bot_spread 2.5

  @doc """
  A SummonPet effect from `owner` (`%{effect, spell4_id}`, and `cast_root`, the
  cast it came from, when a spell cast it).
  """
  @spec summon(map(), non_neg_integer(), map()) :: map()
  def summon(state, owner, %{effect: effect, spell4_id: spell4_id} = spec) do
    cast_root = Map.get(spec, :cast_root)

    # Cast admission can precede another spawn. Check the current roster,
    # excluding the bot this spell would replace, before changing it.
    with %{} <- Map.get(state.player_info, owner),
         %Entity{} = entity <- Map.get(state.entities, owner),
         counts_as_bot? = bot_summon?(spell4_id),
         family = if(counts_as_bot?, do: bot_family(spell4_id)),
         true <- not counts_as_bot? or other_bot_count(live_bot_families(state, owner), family) < @bot_limit do
      now = System.monotonic_time(:millisecond)
      had_bot = has_bot?(Map.get(state.player_info, owner))

      # A pet replaced by one of the same spell: the bot bar stays up (no hide and show again)
      # and the summon's auras stay for the new one.
      state =
        dismiss_where(
          state,
          owner,
          fn _guid, pet -> replaces_pet?(pet, spell4_id, family, cast_root) end,
          true,
          not counts_as_bot?
        )

      # Read after the dismissal: the pets it left are the ones to keep.
      info = Map.get(state.player_info, owner)
      siblings = Enum.count(Map.get(info, :pets, %{}), fn {_guid, pet} -> pet.spell4_id == spell4_id end)
      creature_id = Map.get(effect, :dataBits00, 0)
      duration = Map.get(effect, :durationTime) || 0
      expires_at = if duration > 0, do: now + duration
      faction = Map.get(info.character, :faction_id) || 166

      # A passive pet (the Scientist's scanbot) only follows. Its place: the first that none
      # of the owner's other pets holds, whatever spell summoned them.
      pet = %{
        owner: owner,
        spell4_id: spell4_id,
        cast_root: cast_root,
        expires_at: expires_at,
        passive: Map.get(effect, :passive, false),
        stance: @assist,
        counts_as_bot?: counts_as_bot?,
        place: free_place(info)
      }

      position = behind(entity, pet)

      # It arrives facing its owner's way.
      rotation = {yaw(entity), 0.0, 0.0}

      level = entity.level || 1

      case Creatures.spawn_pet(state.zone_creatures, creature_id, position, level, faction, pet, rotation) do
        {{:ok, guid}, zone_creatures} ->
          # A pet whose model attack is not its own attacks with its pet spell; the pets of
          # one cast take turns to swing (`swing_phase/2`).
          zone_creatures =
            Creatures.update(zone_creatures, guid, fn c ->
              c = Map.put(c, :swing_phase, swing_phase(spell4_id, siblings))

              case pet_attack(spell4_id) do
                nil -> c
                attack -> Map.put(c, :pet_attack, attack)
              end
            end)

          state = %{state | zone_creatures: zone_creatures}
          introduce(state, guid)
          # A bot may take any of the five stances.
          valid = if bot?(pet), do: Enum.sum(@stances), else: 0
          info = Map.update(info, :pets, %{guid => pet}, &Map.put(&1, guid, pet))

          # Retail's order: the pet bars, the bot's stance, then ServerPetSpawned (Assist, all five valid).
          if bot?(pet) do
            show_bot_bars(info)
            send_to(info, %ServerPetStanceChanged{pet_unit_id: guid, stance: @assist})
          end

          send_to(info, %ServerPetSpawned{
            pet_unit_id: guid,
            summoning_spell4_id: spell4_id,
            valid_stances: valid,
            stance: @assist
          })

          Logger.info("[Pets] #{owner} summoned pet #{guid} (creature #{creature_id}, spell #{spell4_id})")
          :telemetry.execute([:bezgelor, :pet, :summon], %{count: 1}, %{creature_id: creature_id})

          state = put_in(state.player_info[owner], info)
          if pet.counts_as_bot?, do: sync_bot_limiter(state, owner), else: state

        {{:error, reason}, _} ->
          Logger.warning("[Pets] #{owner}: pet creature #{creature_id} not summoned: #{inspect(reason)}")

          if had_bot and not has_bot?(info) do
            hide_bot_bars(info, owner, [2, 3])
            hide_bot_bars(info, owner, [1])
          end

          if pet.counts_as_bot?, do: sync_bot_limiter(state, owner), else: state
      end
    else
      _ -> state
    end
  end

  @doc """
  The auto-attack of the pet a summoning spell makes, when its creature's model
  attack is not the pet's. No table joins them (designed links, by the spells'
  descriptions); cached.

    * The Engineer's bots have no Creature2ModelInfo (so no model auto-attack),
      but the tables have "Engineer - Pet - <Bot> - ... Auto Attack - Tier 1"
      spells (Artillery Bot 34521: 30 m, 0.5 s cast; Bruiser Bot 35503: 4 m
      melee), matched by the bot's name in the summoning spell's description
      ("Engineer - Pet Summon - Artillery Bot - Summon").
    * Spectral Swarm's Phantoms (Creature2 23207, 52772) share the Geist's model,
      whose attack is Shadow Peep's (4495: Moxie and Assault Power, which a pet
      has none of, so it hit for 0). "Esper - Spectral  Swarm- Summon Pet - Tier
      N" attacks with "Esper - Spectral Swarm - Auto Attack #1 - Tier N" (#2 is
      its second swing, `CreatureCombat`): the Spectral Swarm tooltip of tier N
      names that spell's damage row (tier 2, 55666: "each deal
      $(eff=132866.input0pct) magic damage", 132866 the row of 55682).
  """
  @spec pet_attack(non_neg_integer()) :: non_neg_integer() | nil
  def pet_attack(summon_spell4_id) do
    key = {__MODULE__, :pet_attack, summon_spell4_id}

    case :persistent_term.get(key, :unset) do
      :unset ->
        attack = find_pet_attack(summon_spell4_id)
        :persistent_term.put(key, attack)
        attack

      attack ->
        attack
    end
  end

  defp find_pet_attack(summon_spell4_id) do
    with {:ok, %{description: description}} when is_binary(description) <-
           BezgelorData.Store.get(:spells, summon_spell4_id) do
      cond do
        match = Regex.run(~r/Pet Summon - (.+?) - /, description) ->
          prefix = "Engineer - Pet - #{Enum.at(match, 1)} - "
          find_spell(&(String.starts_with?(&1, prefix) and String.ends_with?(&1, "Auto Attack - Tier 1")))

        match = Regex.run(~r/^Esper - (.+) - Summon Pet - Tier (\d+)$/, spaced(description)) ->
          [_, name, tier] = match
          wanted = "Esper - #{name} - Auto Attack #1 - Tier #{tier}"
          find_spell(&(spaced(&1) == wanted))

        true ->
          nil
      end
    else
      _ -> nil
    end
  end

  @doc """
  When the `index`th pet (from 0) of one cast of `summon_spell4_id` makes its first swing,
  as a fraction of its swing interval (`CreatureCombat.pet_tick/4`): the pets of one cast
  take turns, evenly spread over one swing (index / n), so that they don't all start the
  same attack animation on the same tick for as long as they live. n is how many of these
  pets one cast summons: the most Proxy rows (Spell4Effects type 26) one spell has that cast
  this summon (Spectral Swarm: 3, so 0, 1/3, 2/3); a pet summoned alone (n 1) swings at once.
  Designed: the tables say all three Phantoms of tiers 2 to 9 arrive together (three Proxy
  rows, no delay; tier 1 delays its second by 50 ms) and nothing about when each swings.
  """
  @spec swing_phase(non_neg_integer(), non_neg_integer()) :: float()
  def swing_phase(summon_spell4_id, index) do
    index / max(per_cast(summon_spell4_id), index + 1)
  end

  @proxy 26

  # The most Proxy rows one spell has that cast `summon_spell4_id`, at least 1; cached.
  defp per_cast(summon_spell4_id) do
    key = {__MODULE__, :per_cast, summon_spell4_id}

    case :persistent_term.get(key, :unset) do
      :unset ->
        n =
          BezgelorData.Store.list(:spell4_effects)
          |> Enum.filter(
            &(Map.get(&1, :effectType) == @proxy and Map.get(&1, :dataBits00) == summon_spell4_id)
          )
          |> Enum.frequencies_by(&Map.get(&1, :spellId))
          |> Map.values()
          |> Enum.max(fn -> 1 end)

        :persistent_term.put(key, n)
        n

      n ->
        n
    end
  end

  defp find_spell(fun) do
    Enum.find_value(BezgelorData.Store.list(:spells), fn spell ->
      if fun.(Map.get(spell, :description) || ""), do: spell.id
    end)
  end

  # A description with its dashes and spaces evened out ("Spectral  Swarm- Summon").
  defp spaced(description),
    do: description |> String.replace(~r/\s*-\s*/, " - ") |> String.replace(~r/\s+/, " ") |> String.trim()

  @doc """
  A pet's unit for its own casts, with its owner's power: the owner's unit
  properties (Assault and Support Power, ratings, damage and healing
  multipliers) over the pet's own. Designed from three pieces of evidence:
  the summoning abilities' tooltips print the pet's damage row with the same
  token as the player's own hits, computed by the client with the player as
  the caster (Spectral Swarm, Geist, the Engineer's bots); the pet rows scale
  with Assault Power and each tier raises only that coefficient (Spectral
  Swarm 0.05316, 0.0579, 0.06264 ... x Assault Power, 2.838 x level in all), so
  with a pet's own (none) a higher tier would add nothing; and retail pets did
  inherit their owner's properties ("Companion: Fixed an issue in which the
  pet would inherit a 0 base healing multiplier", patch notes 2016-08-31). The
  pet stays a non-player caster (the client's GameFormula 712 cap), its
  level is its owner's.
  """
  @spec with_owner_power(map(), map() | nil) :: map()
  def with_owner_power(%{properties: own} = pet_unit, %{properties: owner} = _owner_unit)
      when is_map(owner),
      do: %{pet_unit | properties: Map.merge(own || %{}, owner)}

  def with_owner_power(pet_unit, _owner_unit), do: pet_unit

  @doc "Dismiss the pets `owner` summoned with `spell4_id` (the scanbot: 0)."
  @spec dismiss_spell(map(), non_neg_integer(), non_neg_integer()) :: map()
  def dismiss_spell(state, owner, spell4_id),
    do: dismiss_where(state, owner, fn _guid, pet -> pet.spell4_id == spell4_id end)

  @doc "Dismiss Engineer bots whose summon bases left the owner's active build."
  @spec dismiss_bots(map(), non_neg_integer(), [non_neg_integer()]) :: map()
  def dismiss_bots(state, _owner, []), do: state

  def dismiss_bots(state, owner, removed_bases) do
    dismiss_where(state, owner, fn _guid, pet ->
      pet[:counts_as_bot?] && AbilityPackets.spell4_base(pet.spell4_id) in removed_bases
    end)
  end

  @doc "The guid of `owner`'s pet summoned with `spell4_id`, or nil."
  @spec pet_of(map(), non_neg_integer(), non_neg_integer()) :: non_neg_integer() | nil
  def pet_of(state, owner, spell4_id) do
    pets = get_in(state.player_info, [owner, :pets]) || %{}
    Enum.find_value(pets, fn {guid, pet} -> if pet.spell4_id == spell4_id, do: guid end)
  end

  @doc """
  An order to `owner`'s bots (see the moduledoc): `{:command, n}` (ClientPetCommand),
  `{:stance, pet, stance}` (ClientPetSetStance, pet 0 for every bot) or `{:go_to, point}`.
  """
  @spec order(map(), non_neg_integer(), tuple(), integer()) :: map()
  # A pet bar button (ClientPetCommand / ClientPetBarCommand): the bar shown in `slot` and the
  # button's objectId there. Slots 2 and 3 are one bot's (set 499, Dismiss): their commands go to it.
  def order(state, owner, {:button, slot, index}, now) do
    info = state.player_info[owner]

    with {set, unit} <- bar_in_slot(info, slot),
         {type, command} when type in [11, 12] <- BezgelorData.Store.action_bar_shortcut(set, index) do
      order(state, owner, {:command, command, if(slot in [2, 3], do: unit)}, now)
    else
      _ -> state
    end
  end

  def order(state, owner, {:command, command}, now), do: order(state, owner, {:command, command, nil}, now)

  # Dismiss (objectId 2): the client's GetPetDismissCommand finds a pet's type 11 objectId 2 button.
  def order(state, owner, {:command, 2, only}, _now),
    do: dismiss_where(state, owner, fn guid, pet -> bot?(pet) and only in [nil, guid] end)

  def order(state, owner, {:command, 0, _only}, now) do
    with %{} = info <- state.player_info[owner],
         %{guid: target} <- unit_target(state, info, Map.get(info, :target), now),
         do:
           update_bots(state, owner, fn _guid, pet -> %{pet | attack: target, hold_off: nil} end),
         else: (_ -> state)
  end

  def order(state, owner, {:command, 1, _only}, _now) do
    target = get_in(state.player_info, [owner, :target])

    update_bots(state, owner, fn _guid, pet ->
      %{pet | attack: nil, spot: nil, hold_off: target}
    end)
  end

  def order(state, owner, {:go_to, {_, _, _} = point}, _now) do
    # Each bot holds its own spot beside the point, as it stands beside its owner.
    yaw = yaw(Map.get(state.entities, owner))
    update_bots(state, owner, fn _guid, pet -> %{pet | attack: nil, spot: aside(point, yaw, side(pet))} end)
  end

  def order(state, owner, {:stance, which, stance}, now) when stance in @stances do
    info = state.player_info[owner]

    update_bots(state, owner, fn guid, pet ->
      if which in [0, guid] do
        send_to(info, %ServerPetStanceChanged{pet_unit_id: guid, stance: stance})
        %{pet | stance: stance, spot: if(stance == @stay, do: pet_position(state, guid, now))}
      else
        pet
      end
    end)
  end

  def order(state, owner, order, _now) do
    Logger.debug("[Pets] #{owner}: order #{inspect(order)} not known")
    state
  end

  # Apply `fun` to each of `owner`'s bots (the fields an order uses filled in).
  defp update_bots(state, owner, fun) do
    case Map.get(state.player_info, owner) do
      %{pets: pets} = info when map_size(pets) > 0 ->
        pets =
          Map.new(pets, fn {guid, pet} ->
            pet = Map.merge(%{stance: @assist, attack: nil, spot: nil, hold_off: nil}, pet)
            {guid, if(bot?(pet), do: fun.(guid, pet), else: pet)}
          end)

        put_in(state.player_info[owner], %{info | pets: pets})

      _ ->
        state
    end
  end

  defp pet_position(state, guid, now) do
    case Map.get(state.zone_creatures.creatures, guid) do
      %{} = c -> CreatureCombat.current_position(c, now)
      nil -> nil
    end
  end

  @doc "Dismiss every pet of `owner` (death, leaving, GM)."
  @spec dismiss_all(map(), non_neg_integer()) :: map()
  def dismiss_all(state, owner) do
    state
    |> dismiss_where(owner, fn _guid, _pet -> true end, false)
    |> sync_bot_limiter(owner)
  end

  defp dismiss_where(state, owner, fun, replacing? \\ false, sync_limiter? \\ true) do
    case Map.get(state.player_info, owner) do
      %{pets: pets} = info when map_size(pets) > 0 ->
        {gone, kept} = Enum.split_with(pets, fn {guid, pet} -> fun.(guid, pet) end)

        # The last bot goes: retail hid slots 2 and 3, sent the ServerPetDespawned, then hid slot 1
        # (also when a summon replaces it: the bars come back with the new bot).
        bars_go? = Enum.any?(gone, fn {_, p} -> bot?(p) end) and not Enum.any?(kept, fn {_, p} -> bot?(p) end)
        if bars_go?, do: hide_bot_bars(info, owner, [2, 3])

        state =
          Enum.reduce(gone, state, fn {guid, pet}, state ->
            send_to(info, %ServerPetDespawned{pet_unit_id: guid})

            # The summon's ServerSpellGo listed its SummonPet row on the owner with no end: the
            # client counts the pet active by it (a bot's button stays its Bot Ability) until the
            # cast's entry is removed. The pets of one cast (Spectral Swarm) share it.
            cast = Map.get(pet, :cast_root)

            if is_integer(cast) and
                 not Enum.any?(kept, fn {_, p} -> Map.get(p, :cast_root) == cast end),
               do: send_to(info, %ServerSpellBuffRemove{server_unique_id: cast, targets: [owner]})

            Logger.info("[Pets] #{owner}: pet #{guid} dismissed")

            %{
              state
              | zone_creatures: Creatures.remove(state.zone_creatures, guid),
                creature_casters: Map.delete(state.creature_casters, guid)
            }
          end)

        info = %{info | pets: Map.new(kept)}

        if bars_go?, do: hide_bot_bars(info, owner, [1])
        if not bars_go? and Enum.any?(gone, fn {_, p} -> bot?(p) end), do: show_bot_bars(info)
        info = if replacing?, do: info, else: drop_summon_auras(info, owner, gone, kept)
        state = put_in(state.player_info[owner], info)

        if sync_limiter? and Enum.any?(gone, fn {_guid, pet} -> pet[:counts_as_bot?] end),
          do: sync_bot_limiter(state, owner),
          else: state

      _ ->
        state
    end
  end

  # The limiter is a fluff aura, so changing its count only updates the buff.
  # Its first application still comes from the actual Spell4 proxy.
  defp sync_bot_limiter(state, owner) do
    case state.player_info[owner] do
      %{auras: auras} = info when map_size(auras) > 0 ->
        {info, outbound, _changes} =
          PlayerAuras.set_stack_count(info, owner, @bot_limiter, live_bot_count(state, owner))

        for {:to_all, opcode, data} <- outbound,
            {_guid, %{connection: connection}} <- state.player_info do
          Connection.send_packet(connection, opcode, data)
        end

        put_in(state.player_info[owner], info)

      _ ->
        state
    end
  end

  @doc """
  Every pet's tick: expired pets go; the others follow or attack
  (`CreatureCombat.pet_tick/4`). Returns the state and the casts
  (`{pet_guid, request}`) for the zone to run. O(pets).
  """
  @spec tick(map(), integer()) :: {map(), [{non_neg_integer(), map()}]}
  def tick(state, now) do
    Enum.reduce(state.player_info, {state, []}, fn
      {owner, %{pets: pets}}, {state, casts} when map_size(pets) > 0 ->
        state =
          dismiss_where(state, owner, fn _guid, pet -> is_integer(pet.expires_at) and pet.expires_at <= now end)

        pets = get_in(state.player_info, [owner, :pets]) || %{}

        Enum.reduce(Map.keys(pets), {state, casts}, fn guid, {state, casts} ->
          {state, more} = pet_tick(state, owner, guid, now)
          {state, casts ++ more}
        end)

      _, acc ->
        acc
    end)
  end

  defp pet_tick(state, owner, guid, now) do
    with %{} = info <- state.player_info[owner],
         %Entity{position: owner_position} = entity <- state.entities[owner],
         %{} = c <- Map.get(state.zone_creatures.creatures, guid) do
      pet = info.pets[guid]
      {target, pet} = plan(state, info, owner, pet, c, now)
      # It follows its own place beside the owner: two pets on one point would walk one path.
      follow = Map.get(pet, :spot) || aside(owner_position, yaw(entity), side(pet))
      {c, casts} = CreatureCombat.pet_tick(c, follow, target, now)
      zone_creatures = %{state.zone_creatures | creatures: Map.put(state.zone_creatures.creatures, guid, c)}
      state = put_in(state.player_info[owner].pets[guid], pet)
      {%{state | zone_creatures: zone_creatures}, casts}
    else
      _ -> {state, []}
    end
  end

  # The owner as the faction rules see it (its faction and reputation).
  defp owner_unit(info) do
    character = Map.get(info, :character) || %{}

    %{
      type: :player,
      faction: Map.get(character, :faction_id) || 166,
      reputation: BezgelorWorld.Progress.ReputationCache.get(Map.get(character, :id))
    }
  end

  defp gathering_node?(%{entity_type: 5, creature_id: id}),
    do: BezgelorWorld.Zone.Harvest.gathering_node(id) != nil

  defp gathering_node?(_unit), do: false

  # What a pet attacks (see the moduledoc), and the pet with an order that is over (its
  # target died) dropped.
  defp plan(_state, _info, _owner, %{passive: true} = pet, _c, _now), do: {nil, pet}

  defp plan(state, info, owner, pet, c, now) do
    case unit_target(state, info, Map.get(pet, :attack), now) do
      %{} = target ->
        {target, pet}

      nil ->
        pet = if Map.get(pet, :attack), do: %{pet | attack: nil}, else: pet
        {stance_target(state, info, owner, pet, c, now), pet}
    end
  end

  defp stance_target(state, info, owner, pet, c, now) do
    held = Map.get(pet, :hold_off)

    owners =
      case Map.get(info, :target) do
        ^held -> nil
        guid -> unit_target(state, info, guid, now)
      end

    # The stances as the client's own command spells describe them (Pet Command 69594-69598):
    # Assist "follow you and attack any foe that enters combat with you"; Stay "stay at their current
    # locations and remain out of combat"; Follow (Passive) "follow you and never enter combat";
    # Defensive "follow you and attack any foes that attack you"; Aggressive "follow you and attack all
    # foes which are within their agro range". Retail pets in Follow cast no attack of their own.
    case Map.get(pet, :stance, @assist) do
      stance when stance in [@passive, @stay] ->
        nil

      @assist ->
        owners || nearest(state, info, pet, c, @defend_range, now, &fighting?(state, &1, owner))

      @defensive ->
        if owners && attacking?(state, owners.guid, owner),
          do: owners,
          else: nearest(state, info, pet, c, @defend_range, now, &attacking?(state, &1, owner))

      @aggressive ->
        owners || nearest(state, info, pet, c, @aggro_range, now, fn _ -> true end)

      _ ->
        owners
    end
  end

  # A creature whose current target is `owner` (it attacks the owner).
  defp attacking?(state, guid, owner),
    do: match?(%{ai: %{target_guid: ^owner}}, Map.get(state.zone_creatures.creatures, guid))

  # A creature in combat with `owner` on its threat list.
  defp fighting?(state, guid, owner) do
    match?(
      %{ai: %{state: :combat, threat_table: %{^owner => _}}},
      Map.get(state.zone_creatures.creatures, guid)
    )
  end

  # A scan of the creatures in range each tick: a pet has few around it.
  defp nearest(state, info, pet, c, range, now, keep?) do
    position = CreatureCombat.current_position(c, now)

    state.zone_creatures
    |> Creatures.in_range(position, range, false, now)
    |> Enum.map(& &1.entity.guid)
    |> Enum.reject(&(&1 == Map.get(pet, :hold_off)))
    |> Enum.filter(keep?)
    |> Enum.map(&unit_target(state, info, &1, now))
    |> Enum.reject(&is_nil/1)
    |> Enum.min_by(&distance(&1.position, position), fn -> nil end)
  end

  # The creature `guid`, when it is a living creature the owner may fight.
  defp unit_target(state, info, guid, now) do
    with guid when is_integer(guid) <- guid,
         %{entity: entity} = c <- Creatures.get(state.zone_creatures, guid, now),
         true <- (entity.health || 0) > 0,
         unit = BezgelorWorld.Spell.Unit.from_creature(c),
         # A pet leaves gathering nodes alone (Zone.Harvest), whatever its order or stance.
         false <- gathering_node?(unit),
         true <- Faction.units_hostile?(owner_unit(info), unit) do
      %{guid: guid, position: CreatureCombat.current_position(c, now), hit_radius: 1.0}
    else
      _ -> nil
    end
  end

  @doc "The owner of `guid` when it is a pet, else nil."
  @spec owner(map(), non_neg_integer()) :: non_neg_integer() | nil
  def owner(state, guid), do: Creatures.pet_owner(state.zone_creatures, guid)

  # The pet appears for every player in view range.
  defp introduce(state, guid) do
    with %{entity: %{position: position}} = creature <- Map.get(state.zone_creatures.creatures, guid) do
      packets = CreatureView.packets_for(creature)

      for {player_guid, %{connection: connection}} <- state.player_info,
          %Entity{position: player_position} <- [state.entities[player_guid]],
          distance(player_position, position) <= @view_range do
        CreatureViewers.add(guid, connection)
        send(connection, {:remember_creature, guid})
        Enum.each(packets, fn {opcode, data} -> Connection.send_packet(connection, opcode, data) end)
      end
    end

    :ok
  end

  # A pet of the cast being summoned (`cast_root`, not nil) is kept.
  defp sibling?(pet, cast_root), do: cast_root != nil and Map.get(pet, :cast_root) == cast_root

  # The first place none of the owner's pets holds (`summon/3`).
  defp free_place(info) do
    taken = MapSet.new(Map.get(info, :pets, %{}), fn {_guid, pet} -> Map.get(pet, :place, 0) end)
    Enum.find(Stream.iterate(0, &(&1 + 1)), &(not MapSet.member?(taken, &1)))
  end

  # A pet stands behind its owner: in place 0 straight behind, in the next places alternately
  # to one side and the other of it (`side/1`).
  defp behind(%Entity{position: {x, y, z}} = entity, pet) do
    yaw = yaw(entity)
    # Forward is (-sin yaw, -cos yaw); behind is the opposite.
    aside({x + :math.sin(yaw) * @behind, y, z + :math.cos(yaw) * @behind}, yaw, side(pet))
  end

  # How far to the side of its owner's line a pet's place is: 0, then +1, -1, +2 ... spreads.
  defp side(pet) do
    place = Map.get(pet, :place, 0)
    spread = if bot?(pet), do: @bot_spread, else: @spread
    div(place + 1, 2) * spread * if(rem(place, 2) == 1, do: 1, else: -1)
  end

  # `side` metres square to the facing `yaw` from `point`: (cos yaw, -sin yaw).
  defp aside({x, y, z}, yaw, side), do: {x + :math.cos(yaw) * side, y, z - :math.sin(yaw) * side}

  defp yaw(%Entity{rotation: {yaw, _, _}}) when is_number(yaw), do: yaw / 1
  defp yaw(_entity), do: 0.0

  # The auras a summon put on its owner through its Proxy rows (the Engineer's bots: "Engineer -
  # Limiter" 56487, a lasting Fluff) go with its pets, unless a pet left was summoned by a spell
  # that proxies the same one. The client keeps a bot's button as its Bot Ability while it lasts.
  # The removal is told to the owner only: others' view of their buffs keeps it.
  defp drop_summon_auras(info, owner, gone, kept) do
    still = MapSet.new(Enum.flat_map(kept, fn {_, p} -> summon_proxies(p.spell4_id) end))

    spells =
      gone
      |> Enum.flat_map(fn {_, p} -> summon_proxies(p.spell4_id) end)
      |> Enum.reject(&MapSet.member?(still, &1))

    if spells == [] do
      info
    else
      {info, outbound, _changes} =
        BezgelorWorld.Zone.PlayerAuras.remove(info, owner, &(&1.spell4_id in spells), :removed)

      for {_to, opcode, bin} <- outbound, do: Connection.send_packet(info.connection, opcode, bin)
      info
    end
  end

  defp summon_proxies(spell4_id) do
    for e <- BezgelorData.Store.get_spell4_effects(spell4_id),
        Map.get(e, :effectType) == @proxy,
        id = Map.get(e, :dataBits00, 0),
        id > 0,
        uniq: true,
        do: id
  end

  # The bot bar shown in `slot` and its unit (see @bot_bar), or nil.
  defp bar_in_slot(info, slot) do
    bots = info |> Map.get(:pets, %{}) |> Enum.filter(fn {_, p} -> bot?(p) end) |> Enum.map(&elem(&1, 0)) |> Enum.sort()

    case {slot, bots} do
      {_, []} -> nil
      {1, [first | _]} -> {@bot_bar, first}
      {2, [first | _]} -> {@bot_command_bar, first}
      {3, [_, second | _]} -> {@bot_command_bar, second}
      _ -> nil
    end
  end

  @doc "The ActionBarShortcutSet the pets show in ShortcutSet slot `slot` (the bot bar in 1), or nil."
  @spec shown_bar(map() | nil, non_neg_integer()) :: non_neg_integer() | nil
  def shown_bar(info, 1), do: if(has_bot?(info), do: @bot_bar)
  def shown_bar(_info, _slot), do: nil

  defp bot?(pet), do: is_nil(pet.expires_at) and not pet.passive

  defp has_bot?(info), do: Enum.any?(Map.get(info || %{}, :pets, %{}), fn {_, p} -> bot?(p) end)

  # The bots' bars (see @bot_bar): slot 1 and 2 on the first bot, slot 3 on the second.
  defp show_bot_bars(info) do
    bots = info |> Map.get(:pets, %{}) |> Enum.filter(fn {_, p} -> bot?(p) end) |> Enum.map(&elem(&1, 0)) |> Enum.sort()

    bars =
      case bots do
        [] -> []
        [first] -> [{1, @bot_bar, first}, {2, @bot_command_bar, first}]
        [first, second | _] -> [{1, @bot_bar, first}, {2, @bot_command_bar, first}, {3, @bot_command_bar, second}]
      end

    for {slot, set, unit} <- bars, do: action_bar(info, slot, set, unit)
  end

  # Hide the bots' bars in `slots`; slot 1 goes back to an ActionBarSet aura's bar there, if any.
  defp hide_bot_bars(info, owner, slots) do
    for slot <- slots do
      case slot == 1 and BezgelorWorld.Zone.PlayerAuras.shown_bar(info, 1) do
        set when is_integer(set) -> action_bar(info, 1, set, owner)
        _ -> action_bar(info, slot, 0, 0)
      end
    end
  end

  defp action_bar(%{connection: connection}, slot, set, unit) do
    {:to_player, opcode, bin} = BezgelorWorld.Zone.PlayerAuras.action_bar(unit, slot, set)
    Connection.send_packet(connection, opcode, bin)
  end

  defp action_bar(_info, _slot, _set, _unit), do: :ok

  defp send_to(%{connection: connection}, %module{} = packet) do
    {:ok, writer} = module.write(packet, PacketWriter.new())
    Connection.send_packet(connection, module.opcode(), PacketWriter.to_binary(writer))
  end

  defp distance({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2) + (z1 - z2) * (z1 - z2))
end
