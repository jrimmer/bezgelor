defmodule BezgelorWorld.Spell.CastCompletedTest do
  @moduledoc """
  `{:spell_completed, spell4_id, hit}`: the caster's one signal that a creature's cast ran to
  its end (what the scripts hear as `on_cast_completed`, #287). `{:spell_success, ...}` comes with
  every execution, so a Multiphase spell reports success from its first phase, at 0 ms, and a
  channel on every pulse; only the last execution completes the cast, and an interrupted,
  cancelled or abandoned cast never does.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.{CastMethod, Caster}

  # Eldan Sentinels - Power Surge: Multiphase, seven phases 0.5 s apart, the first at 0 ms.
  @power_surge 43_011
  # Gloomclaw - Rupture: a normal 4 s cast.
  @rupture 44_171
  # Eldan Sentinels - System Restore: a channel of 21 pulses, 1 s apart.
  @system_restore 43_002

  @creature %{guid: 0x4000_0001, type: :creature, position: {1.0, 2.0, 3.0}, rotation: {0.0, 0.0, 0.0}, alive?: true}

  defp start(spell4_id, unit \\ @creature) do
    {caster, actions} = Caster.cast(Caster.new(), %{spell4_id: spell4_id}, unit, 0)
    {cast_id, delay} = scheduled(actions) || flunk("#{spell4_id} did not start: #{inspect(actions)}")
    {caster, cast_id, delay}
  end

  defp scheduled(actions) do
    Enum.find_value(actions, fn
      {:schedule, delay, cast_id} -> {cast_id, delay}
      _ -> nil
    end)
  end

  # Execute the cast until it stops scheduling; the actions of each execution, in order.
  defp run_to_end(caster, cast_id, unit \\ @creature, now \\ 0, acc \\ []) do
    {caster, actions} = Caster.execute(caster, cast_id, unit, now)

    case scheduled(actions) do
      {^cast_id, delay} -> run_to_end(caster, cast_id, unit, now + delay, [actions | acc])
      nil -> {caster, Enum.reverse([actions | acc])}
    end
  end

  defp successes(actions), do: for({:spell_success, id, _} <- actions, do: id)
  defp completions(actions), do: for({:spell_completed, id, _} <- actions, do: id)

  test "the spells are the kinds these tests say they are" do
    assert CastMethod.of(%{base_spell_id: base_of(@power_surge)}) == CastMethod.multiphase()
    assert length(BezgelorData.Store.get_spell_phases(@power_surge)) == 7
    assert CastMethod.of(%{base_spell_id: base_of(@system_restore)}) == CastMethod.channeled()
    assert CastMethod.of(%{base_spell_id: base_of(@rupture)}) == CastMethod.normal()
  end

  defp base_of(spell4_id) do
    {:ok, spell4} = BezgelorData.Store.get(:spells, spell4_id)
    spell4.base_spell_id
  end

  test "a Multiphase cast succeeds in every phase and completes with the last" do
    {caster, cast_id, 0} = start(@power_surge)
    {caster, executions} = run_to_end(caster, cast_id)

    assert length(executions) == 7
    assert Enum.map(executions, &successes/1) == List.duplicate([@power_surge], 7), "a hit per phase, the first at 0 ms"

    assert Enum.map(executions, &completions/1) == List.duplicate([], 6) ++ [[@power_surge]],
           "completed once, in the last phase"

    refute Caster.casting?(caster)
    # After the hit of that phase, before ServerSpellFinish.
    last = List.last(executions)
    assert Enum.find_index(last, &match?({:spell_success, _, _}, &1)) < Enum.find_index(last, &match?({:spell_completed, _, _}, &1))
  end

  test "a channel completes with its last pulse" do
    {caster, cast_id, _} = start(@system_restore)
    {_caster, executions} = run_to_end(caster, cast_id)

    assert length(executions) == 21
    assert Enum.sum(Enum.map(executions, &length(successes(&1)))) == 21
    assert Enum.map(executions, &completions/1) == List.duplicate([], 20) ++ [[@system_restore]]
  end

  test "a normal cast completes with its one execution" do
    {caster, cast_id, 4_000} = start(@rupture)
    {_caster, [execution]} = run_to_end(caster, cast_id)

    assert successes(execution) == [@rupture]
    assert completions(execution) == [@rupture]
  end

  test "an interrupt during the window ends the cast: no later phase runs, nothing completes" do
    {caster, cast_id, 0} = start(@power_surge)

    # Phases 0 to 2 run, then the interrupt lands.
    {caster, first} = Caster.execute(caster, cast_id, @creature, 0)
    {_, delay} = scheduled(first)
    {caster, second} = Caster.execute(caster, cast_id, @creature, delay)
    {caster, third} = Caster.execute(caster, cast_id, @creature, 2 * delay)
    assert completions(first ++ second ++ third) == []
    assert successes(first ++ second ++ third) == List.duplicate(@power_surge, 3)

    {caster, interrupt} = Caster.interrupt(caster, 0)
    # (A creature's zone path ignores the viewers' packet and sends its own; bez-s052.)
    assert [{:to_caster, :server_spell_interrupted1, _}, {:to_others, :server_spell_interrupted1, _}] = interrupt
    refute Caster.casting?(caster)

    # The scheduled execution that was already in flight finds nothing to run.
    assert {^caster, []} = Caster.execute(caster, cast_id, @creature, 3 * delay)
  end

  test "a creature that died or left the fight mid-cast does not complete it" do
    {caster, cast_id, 0} = start(@power_surge)
    {caster, first} = Caster.execute(caster, cast_id, @creature, 0)
    {_, delay} = scheduled(first)

    for gone <- [%{@creature | alive?: false}, Map.put(@creature, :evading?, true)] do
      {caster, actions} = Caster.execute(caster, cast_id, gone, delay)
      assert actions == []
      refute Caster.casting?(caster)
    end
  end

  test "a player's cast has no completion signal (the spell hooks listen to creatures)" do
    player = Map.delete(@creature, :type) |> Map.put(:type, :player)
    {caster, cast_id, _} = start(@power_surge, player)
    {_caster, executions} = run_to_end(caster, cast_id, player)

    assert Enum.all?(executions, &(completions(&1) == []))
    assert Enum.sum(Enum.map(executions, &length(successes(&1)))) == 7
  end
end
