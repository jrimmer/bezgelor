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
      patch notes 2014-07-01). Those stand side by side behind the owner.
    * **AI** (`Zone.CreatureCombat.pet_tick/4`, every creature tick): attack
      the owner's target when it is a living creature hostile to the owner,
      with the pet's auto-attack (its model's, as creatures); otherwise follow
      the owner, staying within 5 m.
    * **Threat and credit:** the pet's damage counts as its owner's (the
      creature fights the owner, the owner gets the kill), so creature AI
      never has to target a pet.
    * **Gone:** with its owner's death, when the owner leaves the zone, and
      by GM action (`dismiss_all/2`).

  Pets live in `Zone.Creatures` (spawn definition `:pet`); the owner's player
  info lists them (`:pets`, `%{guid => %{spell4_id, expires_at}}`).
  """

  require Logger

  alias BezgelorCore.Entity
  alias BezgelorProtocol.{Connection, CreatureView, PacketWriter}
  alias BezgelorProtocol.Packets.World.{ServerPetDespawned, ServerPetSpawned}
  alias BezgelorWorld.{CreatureViewers, Faction}
  alias BezgelorWorld.Zone.{CreatureCombat, Creatures}

  @view_range 200.0
  @behind 2.0
  # Designed: the pets of one cast stand this far apart, side by side.
  @spread 1.5

  @doc """
  A SummonPet effect from `owner` (`%{effect, spell4_id}`, and `cast_root`, the
  cast it came from, when a spell cast it).
  """
  @spec summon(map(), non_neg_integer(), map()) :: map()
  def summon(state, owner, %{effect: effect, spell4_id: spell4_id} = spec) do
    cast_root = Map.get(spec, :cast_root)

    with %{} <- Map.get(state.player_info, owner),
         %Entity{} = entity <- Map.get(state.entities, owner) do
      now = System.monotonic_time(:millisecond)

      state =
        dismiss_where(state, owner, fn _guid, pet ->
          pet.spell4_id == spell4_id and not sibling?(pet, cast_root)
        end)

      # Read after the dismissal: the pets it left are the ones to keep.
      info = Map.get(state.player_info, owner)
      siblings = Enum.count(Map.get(info, :pets, %{}), fn {_guid, pet} -> pet.spell4_id == spell4_id end)
      creature_id = Map.get(effect, :dataBits00, 0)
      duration = Map.get(effect, :durationTime) || 0
      expires_at = if duration > 0, do: now + duration
      faction = Map.get(info.character, :faction_id) || 166
      position = behind(entity, siblings)

      # A passive pet (the Scientist's scanbot) only follows.
      pet = %{
        owner: owner,
        spell4_id: spell4_id,
        cast_root: cast_root,
        expires_at: expires_at,
        passive: Map.get(effect, :passive, false)
      }

      case Creatures.spawn_pet(state.zone_creatures, creature_id, position, entity.level || 1, faction, pet) do
        {{:ok, guid}, zone_creatures} ->
          # A bot without a model auto-attack attacks with its own pet spell.
          zone_creatures =
            case bot_attack(spell4_id) do
              nil -> zone_creatures
              attack -> Creatures.update(zone_creatures, guid, &Map.put(&1, :pet_attack, attack))
            end

          state = %{state | zone_creatures: zone_creatures}
          introduce(state, guid)
          send_to(info, %ServerPetSpawned{pet_unit_id: guid, summoning_spell4_id: spell4_id})
          Logger.info("[Pets] #{owner} summoned pet #{guid} (creature #{creature_id}, spell #{spell4_id})")
          :telemetry.execute([:bezgelor, :pet, :summon], %{count: 1}, %{creature_id: creature_id})

          put_in(state.player_info[owner], Map.update(info, :pets, %{guid => pet}, &Map.put(&1, guid, pet)))

        {{:error, reason}, _} ->
          Logger.warning("[Pets] #{owner}: pet creature #{creature_id} not summoned: #{inspect(reason)}")
          state
      end
    else
      _ -> state
    end
  end

  @doc """
  The auto-attack of the pet a summoning spell makes, when its creature has
  none of its own: the Engineer's bots have no Creature2ModelInfo (so no
  model auto-attack), but the tables have "Engineer - Pet - <Bot> - ... Auto
  Attack - Tier 1" spells (Artillery Bot 34521: 30 m, 0.5 s cast; Bruiser Bot
  35503: 4 m melee), matched by the bot's name in the summoning spell's
  description ("Engineer - Pet Summon - Artillery Bot - Summon"). Designed
  link (no table joins them). Cached.
  """
  @spec bot_attack(non_neg_integer()) :: non_neg_integer() | nil
  def bot_attack(summon_spell4_id) do
    key = {__MODULE__, :bot_attack, summon_spell4_id}

    case :persistent_term.get(key, :unset) do
      :unset ->
        attack = find_bot_attack(summon_spell4_id)
        :persistent_term.put(key, attack)
        attack

      attack ->
        attack
    end
  end

  defp find_bot_attack(summon_spell4_id) do
    with {:ok, %{description: description}} when is_binary(description) <-
           BezgelorData.Store.get(:spells, summon_spell4_id),
         [_, name] <- Regex.run(~r/Pet Summon - (.+?) - /, description) do
      prefix = "Engineer - Pet - #{name} - "

      BezgelorData.Store.list(:spells)
      |> Enum.find_value(fn spell ->
        d = Map.get(spell, :description) || ""
        if String.starts_with?(d, prefix) and String.ends_with?(d, "Auto Attack - Tier 1"), do: spell.id
      end)
    else
      _ -> nil
    end
  end

  @doc "Dismiss the pets `owner` summoned with `spell4_id` (the scanbot: 0)."
  @spec dismiss_spell(map(), non_neg_integer(), non_neg_integer()) :: map()
  def dismiss_spell(state, owner, spell4_id),
    do: dismiss_where(state, owner, fn _guid, pet -> pet.spell4_id == spell4_id end)

  @doc "The guid of `owner`'s pet summoned with `spell4_id`, or nil."
  @spec pet_of(map(), non_neg_integer(), non_neg_integer()) :: non_neg_integer() | nil
  def pet_of(state, owner, spell4_id) do
    pets = get_in(state.player_info, [owner, :pets]) || %{}
    Enum.find_value(pets, fn {guid, pet} -> if pet.spell4_id == spell4_id, do: guid end)
  end

  @doc "Dismiss every pet of `owner` (death, leaving, GM)."
  @spec dismiss_all(map(), non_neg_integer()) :: map()
  def dismiss_all(state, owner), do: dismiss_where(state, owner, fn _guid, _pet -> true end)

  defp dismiss_where(state, owner, fun) do
    case Map.get(state.player_info, owner) do
      %{pets: pets} = info when map_size(pets) > 0 ->
        {gone, kept} = Enum.split_with(pets, fn {guid, pet} -> fun.(guid, pet) end)

        state =
          Enum.reduce(gone, state, fn {guid, _pet}, state ->
            send_to(info, %ServerPetDespawned{pet_unit_id: guid})
            Logger.info("[Pets] #{owner}: pet #{guid} dismissed")

            %{
              state
              | zone_creatures: Creatures.remove(state.zone_creatures, guid),
                creature_casters: Map.delete(state.creature_casters, guid)
            }
          end)

        put_in(state.player_info[owner], %{info | pets: Map.new(kept)})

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
         %Entity{position: owner_position} <- state.entities[owner],
         %{} = c <- Map.get(state.zone_creatures.creatures, guid) do
      target = if get_in(info, [:pets, guid, :passive]), do: nil, else: target(state, info, now)
      {c, casts} = CreatureCombat.pet_tick(c, owner_position, target, now)
      zone_creatures = %{state.zone_creatures | creatures: Map.put(state.zone_creatures.creatures, guid, c)}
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

  # The owner's target, when it is a living creature the owner may fight.
  defp target(state, info, now) do
    with guid when is_integer(guid) <- Map.get(info, :target),
         %{entity: entity} = c <- Creatures.get(state.zone_creatures, guid, now),
         true <- (entity.health || 0) > 0,
         true <- Faction.units_hostile?(owner_unit(info), BezgelorWorld.Spell.Unit.from_creature(c)) do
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

  # The `index`th pet of a cast: the first straight behind the owner, the next ones
  # alternately to one side and the other of it, @spread apart.
  defp behind(%Entity{position: {x, y, z}} = entity, index) do
    yaw =
      case entity.rotation do
        {yaw, _, _} when is_number(yaw) -> yaw
        _ -> 0.0
      end

    side = div(index + 1, 2) * @spread * if(rem(index, 2) == 1, do: 1, else: -1)

    # Forward is (-sin yaw, -cos yaw); behind is the opposite, and (cos yaw, -sin yaw)
    # is square to both.
    {x + :math.sin(yaw) * @behind + :math.cos(yaw) * side, y,
     z + :math.cos(yaw) * @behind - :math.sin(yaw) * side}
  end

  defp send_to(%{connection: connection}, %module{} = packet) do
    {:ok, writer} = module.write(packet, PacketWriter.new())
    Connection.send_packet(connection, module.opcode(), PacketWriter.to_binary(writer))
  end

  defp distance({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2) + (z1 - z2) * (z1 - z2))
end
