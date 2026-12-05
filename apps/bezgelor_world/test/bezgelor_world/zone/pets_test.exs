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

  # A hostile creature 4 m in front of the owner (a Phantom reaches 25 m), the owner's target.
  defp with_foe(state) do
    {{:ok, foe}, zone_creatures} =
      Creatures.spawn_dynamic(state.zone_creatures, %{
        creature_id: 2,
        position: [100.0, 0.0, 96.0],
        faction1: 281,
        faction2: 281,
        stat_overrides: [%{stat_id: 10, value: 20.0}]
      })

    state = %{state | zone_creatures: zone_creatures}
    {put_in(state.player_info[@owner][:target], foe), foe}
  end

  defp swarm(state, cast_root \\ 77),
    do:
      Enum.reduce(1..3, state, fn _, state ->
        summon(state, @swarm_summon, @phantom, cast_root)
      end)

  test "the pets of one cast take turns: Spectral Swarm's Phantoms by thirds, a bot at once" do
    assert Enum.map(0..2, &Pets.swing_phase(@swarm_summon, &1)) == [0.0, 1 / 3, 2 / 3]
    # Tier 1 (36200 casts 33353 three times).
    assert Pets.swing_phase(33353, 2) == 2 / 3
    assert Pets.swing_phase(@artillerybot_summon, 0) == 0.0
  end

  # In game (retest r19, N2): "they appear in a line and animate together so they don't act like
  # three different creatures". Summoned on one tick, all three swung on the same ticks for their
  # whole life, each starting the same attack animation at the same moment.
  test "the three Phantoms of one cast never swing on the same tick, and each keeps swinging" do
    {state, foe} = state() |> swarm() |> with_foe()
    phantoms = Map.keys(pets(state))
    start = System.monotonic_time(:millisecond)

    # 7.5 s of zone ticks (250 ms), inside their 10 s.
    {_state, per_tick} =
      Enum.reduce(0..30, {state, []}, fn n, {state, acc} ->
        {state, casts} = Pets.tick(state, start + n * 250)
        {state, [for({pet, %{target_id: ^foe}} <- casts, do: pet) | acc]}
      end)

    assert Enum.all?(per_tick, &(length(&1) <= 1)),
           "swung together: #{inspect(Enum.reverse(per_tick))}"

    swings = per_tick |> List.flatten() |> Enum.frequencies()

    for pet <- phantoms,
        do: assert(Map.get(swings, pet, 0) >= 2, "#{pet} swung #{Map.get(swings, pet, 0)} times")
  end

  test "each Phantom standing in reach turns to face its target" do
    {state, foe} = state() |> swarm() |> with_foe()
    phantoms = Map.keys(pets(state))
    # This process is the owner's connection, so a viewer of the Phantoms.
    {state, _casts} = Pets.tick(state, System.monotonic_time(:millisecond))
    first = turns()
    assert Enum.sort(for({pet, ^foe} <- first, do: pet)) == Enum.sort(phantoms)

    # Once per target: the next tick sends no turn.
    {_state, _casts} = Pets.tick(state, System.monotonic_time(:millisecond) + 250)
    assert turns() == []

    for pet <- phantoms, do: BezgelorWorld.CreatureViewers.remove(pet, self())
  end

  # The {unit, faced unit} turns sent to this process so far.
  defp turns do
    receive do
      {:"$gen_cast", {:send_packet, :server_entity_command, data}} ->
        %{guid: guid, commands: commands} =
          BezgelorWorld.Test.SpellPacketDecode.entity_command(data)

        for({:face_unit, unit} <- commands, do: {guid, unit}) ++ turns()
    after
      0 -> []
    end
  end

  test "a pet arrives facing its owner's way" do
    state = put_in(state().entities[@owner].rotation, {1.2, 0.0, 0.0})
    state = summon(state, @artillerybot_summon, @artillerybot, 1)
    [guid] = Map.keys(pets(state))

    assert {yaw, _, _} = state.zone_creatures.creatures[guid].entity.rotation
    assert_in_delta yaw, 1.2, 1.0e-6
  end

  test "a summon from no cast (the scanbot's) replaces the pet of its spell" do
    state = summon(state(), @artillerybot_summon, @artillerybot, nil)
    state = summon(state, @artillerybot_summon, @artillerybot, nil)

    assert map_size(pets(state)) == 1
    assert [guid] = Map.keys(pets(state))
    assert Map.has_key?(state.zone_creatures.creatures, guid)
  end
end
