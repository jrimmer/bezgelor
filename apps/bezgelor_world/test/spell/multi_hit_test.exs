defmodule BezgelorWorld.Spell.MultiHitTest do
  @moduledoc """
  Multi-Hit: the extra hit carries its own landed amounts and absorb, damage-over-time ticks do
  not roll one, and the packet carries it as the hit's one additional result.
  """
  use ExUnit.Case, async: true

  alias BezgelorCore.Telegraph
  alias BezgelorData.Store
  alias BezgelorWorld.Spell.{Auras, Caster, DamageCalculator, PlayerProperties, Prerequisite, Procs}
  alias BezgelorWorld.Test.SpellPacketDecode
  alias BezgelorWorld.Zone.SpecHooks

  @pos {100.0, 0.0, 100.0}
  @yaw 1.5
  # Warrior: Kick (its own damage row, no missile).
  @kick 38_017
  # The Medic's "On Start" passive and the Fluff its trigger-251 row casts; Atomize's cast
  # prerequisite (22952) asks for it.
  @medic_start 52_081
  @atomize_fluff 54_913
  @atomize_prerequisite 22_952

  # A Warrior whose every hit Multi-Hits (or never, with chance 0.0).
  defp warrior(chance) do
    %{
      guid: 0x2000_0001,
      type: :player,
      entity_type: 20,
      position: @pos,
      rotation: {@yaw, 0.0, 0.0},
      hit_radius: 1.0,
      faction: 166,
      level: 10,
      health: 600,
      max_health: 600,
      shield: 0,
      max_shield: 0,
      properties: PlayerProperties.base(1, 10) |> Map.merge(%{154 => chance, 112 => 0.3, 29 => 0.0, 60 => 0.0}),
      alive?: true,
      class: 1,
      vitals: %{},
      abilities: [],
      action_set: [],
      auras: []
    }
  end

  defp enemy(health) do
    %{
      guid: 0x4000_0001,
      type: :creature,
      entity_type: 0,
      position: Telegraph.point_for_telegraph(@pos, @yaw + :math.pi() / 2, 2.0),
      rotation: {0.0, 0.0, 0.0},
      hit_radius: 1.0,
      faction: 171,
      level: 3,
      health: health,
      max_health: health,
      shield: 0,
      max_shield: 0,
      properties: %{33 => 0.0, 101 => 0.0, 58 => 0.0, 164 => 0.0, 34 => 0.0, 102 => 0.0},
      alive?: true,
      vitals: %{}
    }
  end

  # The combat log payloads of one Kick at `foe`, its damage amounts and the damage its
  # ServerSpellGo carries.
  defp kick(me, foe) do
    counter = :counters.new(1, [])

    world = %{
      units_near: fn _position, _radius -> [foe] end,
      unit: fn _guid -> foe end,
      random: fn
        95, 103 -> 100
        1, 10_000 -> 10_000
        0, _total -> 0
      end,
      effect_id: fn ->
        :counters.add(counter, 1, 1)
        :counters.get(counter, 1)
      end
    }

    {c, actions} = Caster.cast(Caster.new(), %{spell4_base_id: @kick, target_id: foe.guid}, me, 0)
    actions = run(c, actions, me, world, actions)

    landed =
      Enum.flat_map(actions, fn
        {:impact, _ms, _unit, landed, _blocked} -> landed
        action -> [action]
      end)

    {for({:to_all, :server_combat_log, data} <- landed, do: data),
     for({:damage, _, n, _} <- landed, do: n),
     for(
       {:to_all, :server_spell_go, data} <- actions,
       t <- SpellPacketDecode.go(data).targets,
       %{damage: d} <- t.effects,
       do: d
     )}
  end

  defp run(_c, [], _me, _world, acc), do: acc

  defp run(c, [{:schedule, delay, id} | rest], me, world, acc) do
    {c, more} = Caster.execute(c, id, me, delay, world)
    run(c, rest ++ more, me, world, acc ++ more)
  end

  defp run(c, [_ | rest], me, world, acc), do: run(c, rest, me, world, acc)

  defp hit(extra) do
    %{
      adjusted_damage: 100,
      absorbed_amount: 0,
      killed_target: false,
      multi_hit: %{raw_damage: 30, raw_scaled_damage: extra}
    }
  end

  test "the extra hit lands after the hit and shows its own amounts" do
    {d, dealt} = DamageCalculator.land(%{health: 1_000, absorb: 0}, hit(30))
    assert d.adjusted_damage == 100
    assert d.multi_hit.adjusted_damage == 30
    assert d.multi_hit.absorbed_amount == 0
    assert dealt == 130
  end

  test "an absorb's remainder is the extra hit's, not the main hit's" do
    {d, dealt} = DamageCalculator.land(%{health: 1_000, absorb: 110}, hit(30))
    assert d.absorbed_amount == 100
    assert d.multi_hit.absorbed_amount == 10
    assert d.multi_hit.adjusted_damage == 20
    assert dealt == 20
  end

  test "the extra hit can be the killing one, with its overkill" do
    {d, dealt} = DamageCalculator.land(%{health: 110, absorb: 0}, hit(30))
    assert dealt == 110
    assert d.killed_target
    assert d.multi_hit.overkill_amount == 20
  end

  test "a certain Multi-Hit chance rolls one on a hit and none on a damage-over-time tick" do
    attacker = %{level: 50, type: :player, properties: %{154 => 1.0, 112 => 0.3}}
    victim = %{level: 50, health: 1_000_000, properties: %{}}
    effect = %{damageType: 0, parameterType00: 10, parameterValue00: 100.0}
    random = fn _low, high -> high end

    assert {:hit, %{multi_hit: %{raw_scaled_damage: extra}}} =
             DamageCalculator.calculate(attacker, victim, effect, random: random)

    assert extra >= 0

    assert {:hit, tick} = DamageCalculator.calculate(attacker, victim, effect, random: random, periodic: true)
    refute Map.has_key?(tick, :multi_hit)
  end

  test "no chance, no Multi-Hit: the Go carries the hit with no additional result" do
    {logs, damage, go} = kick(warrior(0.0), enemy(50_000))
    assert [%{multi_hit: nil}] = go
    assert [_] = damage
    assert logs == []
  end

  # The client logs the hit and its Multi-Hit from the Go (WildStar64.exe 0x140563dc0); a combat log
  # entry of either was a second line.
  test "a Multi-Hit rides on the Go as the hit's additional result, with no combat log entry" do
    {logs, [dealt], [main]} = kick(warrior(1.0), enemy(50_000))
    multi = main.multi_hit
    assert main.adjusted_damage > 0 and multi.adjusted_damage > 0
    assert main.adjusted_damage + multi.adjusted_damage == dealt
    assert multi.raw_damage > 0
    assert multi.shield_absorb_amount == 0 and multi.glance_amount == 0 and multi.overheal == 0
    assert logs == []
  end

  test "when the extra hit kills, the additional result has the overkill and the hit none" do
    {_logs, [full], _go} = kick(warrior(0.0), enemy(50_000))
    {_logs, _, [main]} = kick(warrior(1.0), enemy(full + 1))
    assert main.killed_target
    assert main.overkill_amount == 0
    assert main.multi_hit.overkill_amount > 0
  end

  # Atomize is lit by the client while the Fluff is on the player (cast prerequisite 22952, which
  # the server does not enforce).
  test "Atomize's prerequisite is refused without the Fluff and met with it" do
    {:ok, %{prerequisiteTypeId0: 15, value0: @atomize_fluff}} = Store.get_prerequisite(@atomize_prerequisite)
    refute Prerequisite.met?(@atomize_prerequisite, %{warrior(0.0) | class: 4})
    assert Prerequisite.met?(@atomize_prerequisite, %{warrior(0.0) | class: 4, auras: [@atomize_fluff]})
  end

  test "the Medic's On Start passive is cast, and only its Multi-Hit proc fires" do
    assert @medic_start in SpecHooks.aura_spells(%{class: 4, level: 50}, BezgelorDb.ActionSets.new_state(), 50)

    proc = fn id, trigger, spell ->
      %{
        effect_unique_id: id,
        effect_id: id,
        spell4_id: @medic_start,
        type: 14,
        caster_guid: 7,
        cast_id: 1,
        duration: 0,
        proc: %{trigger: trigger, spell4_id: spell, chance: 1.0, target: 9, cooldown_ms: 250, times: 5, window_at: nil}
      }
    end

    {auras, _} = Auras.add(%{}, proc.(1, 251, @atomize_fluff), 0)
    {auras, _} = Auras.add(auras, proc.(2, 12, 52_449), 0)

    # The Gamma Rays actuator on trigger 12 stays off.
    assert {_, [], []} = Procs.fire(auras, :dealt_damage, 7, 9, 0)

    # dataBits05 5 is per window, not a number of charges.
    Enum.reduce(0..11, auras, fn i, auras ->
      assert {auras, [], [{7, %{spell4_id: @atomize_fluff}}]} = Procs.fire(auras, :dealt_multi_hit, 7, 9, i * 250)
      auras
    end)
  end
end
