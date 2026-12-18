defmodule BezgelorWorld.Spell.WarriorEnergyCostTest do
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorWorld.Ability.Persistence
  alias BezgelorWorld.Spell.Caster
  alias BezgelorWorld.Zone.Instance

  @energy 6
  # UnitProperty2 117 (Energy Decay multiplier): 0 stops the Kinetic Energy decay,
  # so only the spells change the energy.
  @decay_multiplier 117

  @whirlwind 33_802
  @plasma_wall 23_169
  @plasma_wall_glance_listener 228_474

  test "Whirlwind spends 250 Kinetic Energy once for its whole channel" do
    {zone, player} = warrior(9_192)
    set_energy(zone, player, 1_000.0)

    cast(zone, player, {:spell4, @whirlwind})
    eventually(fn -> Caster.casting?(zone_state(zone).player_info[player].caster) end)

    finished =
      eventually(fn ->
        info = zone_state(zone).player_info[player]
        if not Caster.casting?(info.caster), do: info
      end)

    # All six pulses ran (250 a pulse would end the channel after four).
    assert finished.vitals[@energy] == 750.0
  end

  test "Plasma Wall drains 50 every 0.5s instead of an up-front cost and ends below 250" do
    {zone, player} = warrior(9_191)
    Persistence.reset(9_191)
    set_bar(zone, player, [@plasma_wall])
    set_energy(zone, player, 1_000.0)

    cast(zone, player, @plasma_wall)
    assert eventually(fn -> listener(zone, player) end)

    # No 250 paid on cast: at most the first drain tick has run.
    assert energy(zone, player) in [950.0, 1_000.0]

    # Its own drain (Spell4 87477 "KE Drain Tick", -50 every 0.5 s) keeps running.
    assert eventually(fn -> energy(zone, player) <= 900.0 end, 1_500)

    set_energy(zone, player, 249.0)
    assert eventually(fn -> is_nil(listener(zone, player)) end, 2_000)
  end

  defp warrior(id) do
    {zone, _world} = start_zone()
    player = enter_player(zone, id, class: 1, level: 50, health: 100_000)

    update_player(zone, player, fn info ->
      Map.update(info, :properties, %{@decay_multiplier => 0.0}, &Map.put(&1, @decay_multiplier, 0.0))
    end)

    {zone, player}
  end

  defp energy(zone, player), do: zone_state(zone).player_info[player].vitals[@energy]

  defp set_energy(zone, player, amount),
    do: update_player(zone, player, &put_in(&1.vitals[@energy], amount))

  defp set_bar(zone, player, actions),
    do: update_player(zone, player, &put_in(&1.spells.action_set, actions))

  defp update_player({world, instance}, player, fun) do
    :sys.replace_state(Instance.via_tuple(world, instance), fn state ->
      update_in(state.player_info[player], fun)
    end)
  end

  defp listener(zone, player) do
    zone_state(zone).player_info[player]
    |> Map.get(:auras, %{})
    |> Map.values()
    |> Enum.find(&(&1.effect_id == @plasma_wall_glance_listener))
  end
end
