defmodule BezgelorWorld.Zone.PetAttacksTest do
  @moduledoc """
  What a class pet attacks with (`BezgelorWorld.Zone.Pets.pet_attack/1`) and with whose power
  (`BezgelorWorld.Zone.Pets.with_owner_power/2`), with the client's tables.
  """
  use ExUnit.Case, async: true

  alias BezgelorCore.Entity
  alias BezgelorData.Store
  alias BezgelorWorld.Spell.{DamageCalculator, PlayerProperties, Unit}
  alias BezgelorWorld.Zone.{Creatures, Pets}

  @owner 0x2000_0001
  @level 20
  # Spectral Swarm: the summons each tier's ability casts, and their Phantoms.
  @swarm_summon_t1 33353
  @swarm_summon_t2 55674
  @swarm_summon_t9 55681
  @phantom_t2 52772
  # "Esper - Spectral Swarm - Auto Attack #1 - Tier N": the rows the tooltips name.
  @swarm_attack_t1 26385
  @swarm_attack_t2 55682
  @swarm_attack_t9 55690
  # Spectral Swarm tier 2's tooltip: "each deal $(eff=132866.input0pct) magic damage".
  @swarm_attack_t2_damage 132_866
  @artillerybot_summon 42814
  @artillerybot_attack 34521

  defp state do
    entity = %Entity{
      guid: @owner,
      type: :player,
      position: {100.0, 0.0, 100.0},
      rotation: {0.0, 0.0, 0.0},
      level: @level
    }

    %{
      zone_creatures: Creatures.new(1),
      creature_casters: %{},
      entities: %{@owner => entity},
      player_info: %{@owner => %{connection: self(), character: %{faction_id: 166}, pets: %{}}}
    }
  end

  defp summon(state, spell4_id, creature_id) do
    spec = %{effect: %{dataBits00: creature_id, durationTime: 10_000}, spell4_id: spell4_id}
    state = Pets.summon(state, @owner, spec)
    [guid] = Map.keys(state.player_info[@owner].pets)
    {state, guid}
  end

  # A level 20 Esper with 200 Assault Power.
  defp owner_unit do
    %{
      guid: @owner,
      type: :player,
      entity_type: 20,
      level: @level,
      properties: PlayerProperties.base(3, @level) |> Map.put(35, 200.0)
    }
  end

  defp victim do
    %{guid: 0x4000_0001, type: :creature, entity_type: 0, level: @level, properties: %{}}
  end

  defp effect(id), do: Enum.find(Store.get_spell4_effects(@swarm_attack_t2), &(&1.id == id))

  test "Spectral Swarm's Phantoms attack with their tier's Auto Attack #1, the row its tooltip names" do
    assert Pets.pet_attack(@swarm_summon_t1) == @swarm_attack_t1
    assert Pets.pet_attack(@swarm_summon_t2) == @swarm_attack_t2
    assert Pets.pet_attack(@swarm_summon_t9) == @swarm_attack_t9
  end

  test "the Engineer's bots keep their own attacks" do
    assert Pets.pet_attack(@artillerybot_summon) == @artillerybot_attack
  end

  test "a Phantom attacks its owner's hostile target with Spectral Swarm's auto attack" do
    {state, pet} = summon(state(), @swarm_summon_t2, @phantom_t2)

    {{:ok, foe}, zone_creatures} =
      Creatures.spawn_dynamic(state.zone_creatures, %{
        creature_id: 2,
        position: [100.0, 0.0, 104.0],
        faction1: 281,
        faction2: 281,
        stat_overrides: [%{stat_id: 10, value: @level / 1}]
      })

    state = %{state | zone_creatures: zone_creatures}
    state = put_in(state.player_info[@owner][:target], foe)

    {_state, casts} = Pets.tick(state, System.monotonic_time(:millisecond))
    assert [{^pet, %{spell4_id: @swarm_attack_t2, target_id: ^foe}}] = casts
  end

  test "a pet's casts carry its owner's power: a Phantom hits for what Spectral Swarm's tooltip shows" do
    {state, pet} = summon(state(), @swarm_summon_t2, @phantom_t2)
    pet_unit = Unit.from_creature(state.zone_creatures.creatures[pet])
    row = effect(@swarm_attack_t2_damage)

    # The tooltip's value: the client's EffectValue with the Esper as the caster,
    # 0.0579 x Assault Power (200 rating x 0.25, GameFormula 1266; rounded) + 2.838 x level 20.
    tooltip = DamageCalculator.base_value(owner_unit(), victim(), row)
    assert_in_delta tooltip, round(0.0579 * 200 * 0.25) + 2.838 * @level, 0.01

    # On its own power (none) the Phantom hit for the level part only.
    assert_in_delta DamageCalculator.base_value(pet_unit, victim(), row), 2.838 * @level, 0.01

    hit = DamageCalculator.base_value(Pets.with_owner_power(pet_unit, owner_unit()), victim(), row)
    assert_in_delta hit, tooltip, 0.01
  end
end
