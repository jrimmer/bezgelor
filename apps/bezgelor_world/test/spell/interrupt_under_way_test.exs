defmodule BezgelorWorld.Spell.InterruptUnderWayTest do
  @moduledoc """
  `Caster.interrupt_under_way/3`, a creature's casts against an interrupting crowd control:
  the casts under way (a cast bar, a channel) stop; an instant cast waiting only for its
  execution goes on. The Moment of Opportunity an interrupt starts is such a cast, and the
  same execution can interrupt again (a unit inside two hit areas is hit twice): bug report
  54, the second NPE Sim-Turret whose Moment of Opportunity the second stun dropped.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.Caster

  # The NPE Sim-Turret's Charging (an 8 s cast) and its Moment of Opportunity (instant).
  @charging 86_978
  @moo 85_472
  @cc_interrupt 0x101

  @turret %{guid: 0x4000_0001, type: :creature, position: {1.0, 2.0, 3.0}, rotation: {0.0, 0.0, 0.0}, alive?: true}

  defp start(caster, spell4_id, now) do
    {caster, actions} =
      Caster.cast(caster, %{spell4_id: spell4_id, target_id: @turret.guid, user_initiated: false, ignore_global_cooldown: true}, @turret, now)

    {:schedule, _delay, cast_id} = Enum.find(actions, &match?({:schedule, _, _}, &1)) || flunk("#{spell4_id} did not start: #{inspect(actions)}")
    {caster, cast_id}
  end

  test "a cast with a cast bar is interrupted" do
    {caster, charging} = start(Caster.new(), @charging, 0)
    {caster, actions, stopped} = Caster.interrupt_under_way(caster, @cc_interrupt)

    assert Map.keys(stopped) == [charging]
    assert actions != [], "no ServerSpellInterrupted1"
    refute Caster.casting?(caster)
  end

  # (Its execution, Turret Immune removed and the turret open to damage, is
  # BezgelorWorld.Tutorial.NpeTurretTest's.)
  test "an instant cast waiting for its execution goes on" do
    {caster, charging} = start(Caster.new(), @charging, 0)
    {caster, _actions, _stopped} = Caster.interrupt_under_way(caster, @cc_interrupt)
    {caster, moo} = start(caster, @moo, 10)

    # A second interrupting effect of the same execution: nothing is under way.
    {caster, actions, stopped} = Caster.interrupt_under_way(caster, @cc_interrupt)
    assert stopped == %{}
    assert actions == []
    assert Map.keys(caster.pending) == [moo]
    refute Map.has_key?(caster.pending, charging)
  end

  # SpellForceRemoveChanneled (51): only the casts of the spell or base it names.
  test "interrupt_matching/4 stops the casts it picks and leaves the others" do
    {caster, charging} = start(Caster.new(), @charging, 0)
    {caster, moo} = start(caster, @moo, 10)

    {caster, actions, stopped} = Caster.interrupt_matching(caster, &(&1.id == @charging), 0x08)

    assert Map.keys(stopped) == [charging]
    assert actions != []
    assert Map.keys(caster.pending) == [moo]
  end

  test "interrupt/3 still stops every pending cast (death, leaving combat)" do
    {caster, _charging} = start(Caster.new(), @charging, 0)
    {caster, _moo} = start(caster, @moo, 10)
    {caster, _actions} = Caster.interrupt(caster, @cc_interrupt)
    refute Caster.casting?(caster)
  end
end
