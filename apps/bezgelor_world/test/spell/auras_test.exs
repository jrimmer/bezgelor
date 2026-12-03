defmodule BezgelorWorld.Spell.AurasTest do
  @moduledoc """
  The aura container (stacking from Spell4StackGroup, removal selectors,
  expiry, ticks), its packets (checked by the client's parser), procs and
  interrupt armor, with the client's own tables.
  """
  use ExUnit.Case, async: true

  alias BezgelorProtocol.ClientOracle
  alias BezgelorWorld.Spell.{AuraPackets, Auras, InterruptArmor, Procs}

  @me 0x2000_0001
  @other 0x2000_0002
  @mob 0x4000_0001

  # Medic Power Charge (group 1450: cap 2, type 1), Analyze Weakness' debuff
  # (1290: cap 1, type 1), Phantasmal Armor (387: cap 1, type 0), Spell
  # Surge's buff (group list with spell group 615), "Add 5 Volatility" (group 2).
  @power_charge 42569
  @analyze_debuff 60738
  @phantasmal_armor 32823
  @surge_buff 47439
  @test_dot 42145

  defp aura(spell4_id, opts) do
    Map.merge(
      %{
        effect_unique_id: Keyword.get(opts, :id, System.unique_integer([:positive])),
        effect_id: 1,
        spell4_id: spell4_id,
        type: 17,
        cc_state: Keyword.get(opts, :cc),
        caster_guid: Keyword.get(opts, :caster, @me),
        cast_id: Keyword.get(opts, :cast, 1),
        duration: Keyword.get(opts, :duration, 10_000)
      },
      Map.new(Keyword.get(opts, :extra, %{}))
    )
  end

  defp add(auras, a, now \\ 0) do
    {auras, events} = Auras.add(auras, a, now)
    {auras, events}
  end

  describe "stacking (Spell4StackGroup)" do
    test "the same spell from the same caster refreshes (ungrouped group 2)" do
      {auras, _} = add(%{}, aura(@test_dot, id: 1, cast: 1))
      {auras, events} = add(auras, aura(@test_dot, id: 2, cast: 2), 500)

      assert Map.keys(auras) == [2]
      assert [{:removed, %{effect_unique_id: 1}, :replaced}, {:added, %{effect_unique_id: 2}}] = events
      assert auras[2].expires_at == 10_500
    end

    test "different casters' copies of an ungrouped spell stay apart" do
      {auras, _} = add(%{}, aura(@test_dot, id: 1, cast: 1))
      {auras, _} = add(auras, aura(@test_dot, id: 2, cast: 1, caster: @other))
      assert map_size(auras) == 2
    end

    test "Power Charge stacks to its cap of 2 (one application carries the count)" do
      {auras, _} = add(%{}, aura(@power_charge, id: 1, cast: 1, duration: 0))
      {auras, e2} = add(auras, aura(@power_charge, id: 2, cast: 2, duration: 0))
      {auras, e3} = add(auras, aura(@power_charge, id: 3, cast: 3, duration: 0))

      assert Map.keys(auras) == [3]
      assert auras[3].stacks == 2
      assert Enum.any?(e2, &match?({:stacks, %{effect_unique_id: 2}, 2}, &1))
      assert Enum.any?(e3, &match?({:stacks, %{effect_unique_id: 3}, 2}, &1))
    end

    test "a shared (type 1) debuff from another caster replaces the first" do
      {auras, _} = add(%{}, aura(@analyze_debuff, id: 1, cast: 1))
      {auras, events} = add(auras, aura(@analyze_debuff, id: 2, cast: 7, caster: @other))
      assert Map.keys(auras) == [2]
      assert [{:removed, _, :replaced}, {:added, _}] = events
    end

    test "a per-caster (type 0) buff from two casters stays twice" do
      {auras, _} = add(%{}, aura(@phantasmal_armor, id: 1, cast: 1))
      {auras, _} = add(auras, aura(@phantasmal_armor, id: 2, cast: 7, caster: @other))
      assert map_size(auras) == 2
    end

    test "effects of one cast are one application" do
      {auras, _} = add(%{}, aura(@power_charge, id: 1, cast: 1))
      {auras, events} = add(auras, aura(@power_charge, id: 2, cast: 1))
      assert map_size(auras) == 2
      assert [{:added, _}] = events
    end
  end

  describe "expiry, ticks, removal" do
    test "a duration of 0 lasts until removed; timed auras expire" do
      {auras, _} = add(%{}, aura(@surge_buff, id: 1, duration: 0))
      {auras, _} = add(auras, aura(@test_dot, id: 2, cast: 2, duration: 1_000))
      assert auras[1].expires_at == nil

      {auras, events} = Auras.expire(auras, 1_000)
      assert Map.keys(auras) == [1]
      assert [{:removed, %{effect_unique_id: 2}, :expired}] = events
    end

    test "periodic auras tick every tickTime while they last" do
      periodic = %{kind: :heal, tick_ms: 2_000}
      {auras, _} = add(%{}, aura(41334, id: 1, duration: 4_000, extra: %{periodic: periodic}))
      assert auras[1].next_tick_at == 2_000
      assert {_, []} = Auras.advance_ticks(auras, 1_999)
      {auras, [_]} = Auras.advance_ticks(auras, 2_000)
      {auras, [_]} = Auras.advance_ticks(auras, 4_000)
      assert {_, []} = Auras.advance_ticks(auras, 6_000)
    end

    test "selectors: spell group, spell, base, class, CC mask, stealth" do
      {auras, _} = add(%{}, aura(@surge_buff, id: 1, cast: 1, duration: 0))
      {auras, _} = add(auras, aura(38784, id: 2, cast: 2, extra: %{stealth: true}))
      {auras, _} = add(auras, aura(38017, id: 3, cast: 3, cc: 8))

      assert {%{2 => _, 3 => _}, [{:removed, _, :removed}]} = Auras.remove(auras, {:spell_group, 615}, :removed)
      assert {_, [_]} = Auras.remove(auras, {:spell4, @surge_buff}, :removed)
      assert {_, [_]} = Auras.remove(auras, {:spell4_base, 31370}, :removed)
      assert {%{1 => _, 3 => _}, _} = Auras.remove(auras, :stealth, :removed)
      # CCStateBreak's mask: bit 8 (Knockdown).
      assert {%{1 => _, 2 => _}, _} = Auras.remove(auras, {:cc_mask, Bitwise.bsl(1, 8)}, :removed)
      assert {^auras, []} = Auras.remove(auras, {:cc_mask, 1}, :removed)
    end

    test "dispel by Spell4Base.spellClass, limited to a count of applications" do
      # Phantasmal Armor's class (BuffDispellable, 36) on two casts.
      class = Auras.spell_class(@phantasmal_armor)
      {auras, _} = add(%{}, aura(@phantasmal_armor, id: 1, cast: 1))
      {auras, _} = add(auras, aura(@phantasmal_armor, id: 2, cast: 2, caster: @other))
      {left, removed} = Auras.remove(auras, {:spell_class, class}, :dispelled, limit: 1)
      assert map_size(left) == 1 and length(removed) == 1
    end
  end

  describe "packets" do
    test "a removed application sends CC remove, its combat log entry and buff remove; stacks send BuffsUpdate" do
      {auras, _} = add(%{}, aura(38017, id: 3, cast: 9, cc: 8))
      {auras, events} = Auras.remove(auras, {:cast_id, 9}, :removed)
      packets = AuraPackets.for_events(@mob, events, auras)
      assert [:server_entity_cc_state_remove, :server_combat_log, :server_spell_buff_remove] = Enum.map(packets, &elem(&1, 0))
      for {op, bin} <- packets, do: assert(:ok = ClientOracle.accepts?(op, bin))

      {auras, _} = add(%{}, aura(@power_charge, id: 1, cast: 1))
      {auras, events} = add(auras, aura(@power_charge, id: 2, cast: 2))
      packets = AuraPackets.for_events(@me, events, auras)
      assert {:server_spell_buffs_update, update} = List.last(packets)
      if ClientOracle.available?(), do: assert(:ok = ClientOracle.accepts?(:server_spell_buffs_update, update))
      # The replaced first cast's buff goes.
      assert Enum.any?(packets, &match?({:server_spell_buff_remove, _}, &1))
    end

    test "an aura that expires while its cast has others left sends no buff remove" do
      {auras, _} = add(%{}, aura(@test_dot, id: 1, cast: 4, duration: 1_000))
      {auras, _} = add(auras, aura(@test_dot, id: 2, cast: 4, duration: 5_000))
      {auras, events} = Auras.expire(auras, 1_000)
      assert AuraPackets.for_events(@mob, events, auras) == []
    end
  end

  describe "procs" do
    defp proc_aura(trigger, opts \\ []) do
      proc = %{
        trigger: trigger,
        spell4_id: Keyword.get(opts, :spell, 72838),
        chance: Keyword.get(opts, :chance, 1.0),
        target: Keyword.get(opts, :target, 9),
        cooldown_ms: Keyword.get(opts, :cooldown, 1_000),
        charges: Keyword.get(opts, :charges, 0),
        ready_at: nil
      }

      aura(38784, id: 1, duration: 0, extra: %{proc: proc})
    end

    test "a took-damage proc casts its spell from the aura's caster, with its internal cooldown" do
      {auras, _} = add(%{}, proc_aura(16))
      {auras, [], [{@me, %{spell4_id: 72838, user_initiated: false}}]} = Procs.fire(auras, :took_damage, @me, @mob, 0)
      assert {_, [], []} = Procs.fire(auras, :took_damage, @me, @mob, 500)
      assert {_, [], [_]} = Procs.fire(auras, :took_damage, @me, @mob, 1_000)
      assert {_, [], []} = Procs.fire(auras, :dealt_damage, @me, @mob, 5_000)
    end

    test "target 4 is the event's other unit; charges run out; chance rolls" do
      {auras, _} = add(%{}, proc_aura(12, target: 4, charges: 1, spell: 69138))
      {left, [{:removed, _, :consumed}], [{@me, %{target_id: @mob}}]} = Procs.fire(auras, :dealt_damage, @me, @mob, 0)
      assert left == %{}

      {auras, _} = add(%{}, proc_aura(12, chance: 0.25))
      assert {_, [], []} = Procs.fire(auras, :dealt_damage, @me, @mob, 0, random: fn -> 0.5 end)
      assert {_, [], [_]} = Procs.fire(auras, :dealt_damage, @me, @mob, 0, random: fn -> 0.2 end)
    end
  end

  describe "interrupt armor" do
    test "aura armor goes first, then base armor; none left lets the CC through" do
      {auras, _} = add(%{}, aura(76766, id: 1, extra: %{interrupt_armor: 1}))
      assert Auras.interrupt_armor(auras) == 1
      {:blocked, 2, auras} = InterruptArmor.hit(2, auras)
      assert Auras.interrupt_armor(auras) == 0
      assert {:blocked, 1, _} = InterruptArmor.hit(2, auras)
      assert {:applies, 0, _} = InterruptArmor.hit(0, auras)
    end

    test "which crowd control interrupts" do
      assert InterruptArmor.interrupt?(0) and InterruptArmor.interrupt?(8) and InterruptArmor.interrupt?(22)
      refute InterruptArmor.interrupt?(2) or InterruptArmor.interrupt?(21) or InterruptArmor.interrupt?(13)
    end
  end

  test "a UnitStateSet aura of state 22 makes its holder invulnerable; another state does not" do
    assert Auras.invulnerable?(%{1 => %{unit_state: 22}})
    refute Auras.invulnerable?(%{1 => %{unit_state: 3}, 2 => %{cc_state: 0}})
    refute Auras.invulnerable?(%{})
  end
end
