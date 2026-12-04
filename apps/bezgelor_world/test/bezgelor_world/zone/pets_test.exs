defmodule BezgelorWorld.Zone.PetsTest do
  @moduledoc """
  `BezgelorWorld.Zone.Pets.summon/3` in a zone's state, with the client's tables: which
  pets a summon replaces and where the new ones stand.
  """
  use ExUnit.Case, async: true

  alias BezgelorCore.Entity
  alias BezgelorWorld.Zone.{Creatures, Pets}

  @owner 0x2000_0001
  # Spectral Swarm tier 2: 55666 casts 55674 three times (Phantom, Creature2 52772).
  @swarm_summon 55674
  @phantom 52772
  # Artillerybot (Exile).
  @artillerybot_summon 42814
  @artillerybot 59846

  defp state do
    entity = %Entity{
      guid: @owner,
      type: :player,
      position: {100.0, 0.0, 100.0},
      rotation: {0.0, 0.0, 0.0},
      level: 20
    }

    %{
      zone_creatures: Creatures.new(1),
      creature_casters: %{},
      entities: %{@owner => entity},
      player_info: %{@owner => %{connection: self(), character: %{faction_id: 166}, pets: %{}}}
    }
  end

  defp summon(state, spell4_id, creature_id, cast_root) do
    spec = %{effect: %{dataBits00: creature_id, durationTime: 10_000}, spell4_id: spell4_id}
    spec = if cast_root, do: Map.put(spec, :cast_root, cast_root), else: spec
    Pets.summon(state, @owner, spec)
  end

  defp pets(state), do: state.player_info[@owner].pets

  defp positions(state),
    do: for({guid, _} <- pets(state), do: state.zone_creatures.creatures[guid].entity.position)

  defp distance({x1, _, z1}, {x2, _, z2}), do: :math.sqrt((x1 - x2) ** 2 + (z1 - z2) ** 2)

  test "the three Phantoms of one Spectral Swarm cast all stay, side by side" do
    state =
      Enum.reduce(1..3, state(), fn _, state -> summon(state, @swarm_summon, @phantom, 77) end)

    assert map_size(pets(state)) == 3
    assert Enum.all?(Map.keys(pets(state)), &Map.has_key?(state.zone_creatures.creatures, &1))

    [a, b, c] = positions(state)
    assert Enum.min([distance(a, b), distance(a, c), distance(b, c)]) >= 1.5
    # All behind the owner (facing yaw 0 is -z: behind is +z), within a few metres.
    for {_, _, z} = p <- [a, b, c],
        do: assert(z > 100.0 and distance(p, {100.0, 0.0, 100.0}) < 4.0)
  end

  test "another Spectral Swarm cast replaces the three Phantoms of the last one" do
    state =
      Enum.reduce(1..3, state(), fn _, state -> summon(state, @swarm_summon, @phantom, 77) end)

    old = Map.keys(pets(state))

    state =
      Enum.reduce(1..3, state, fn _, state -> summon(state, @swarm_summon, @phantom, 78) end)

    assert map_size(pets(state)) == 3
    assert Enum.all?(pets(state), fn {_, pet} -> pet.cast_root == 78 end)
    refute Enum.any?(old, &Map.has_key?(state.zone_creatures.creatures, &1))
  end

  test "an Artillerybot summoned again replaces the first, and the owner's list holds only the new one" do
    state = summon(state(), @artillerybot_summon, @artillerybot, 1)
    [first] = Map.keys(pets(state))
    state = summon(state, @artillerybot_summon, @artillerybot, 2)

    assert [second] = Map.keys(pets(state))
    assert second != first
    refute Map.has_key?(state.zone_creatures.creatures, first)
  end

  test "a summon from no cast (the scanbot's) replaces the pet of its spell" do
    state = summon(state(), @artillerybot_summon, @artillerybot, nil)
    state = summon(state, @artillerybot_summon, @artillerybot, nil)

    assert map_size(pets(state)) == 1
    assert [guid] = Map.keys(pets(state))
    assert Map.has_key?(state.zone_creatures.creatures, guid)
  end
end
