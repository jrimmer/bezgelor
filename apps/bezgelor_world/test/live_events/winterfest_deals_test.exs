defmodule BezgelorWorld.LiveEvents.WinterfestDealsTest do
  @moduledoc """
  The Deals station of Protostar Winterfest's SuperMall (public event 679) at the engine level: the
  station's objective lines from the mall stations' data file, then what the engine does with them.

  Retail: "Use your PrICE Bar to freeze Deal Mobiles, then grab them before they're gone" (4476, 15 of
  them; the bar's cast on a Deal Mobile credits it), with "Freeze and grab all the deals before the time
  runs out" (4543, two minutes, beside 4476 and done with it). The station opens with its gather
  objective (4574, "outside at the Gift Tower Center"). The step order belongs to the 679 definition
  (`public_event_definitions.json`); these tests drive the station's own two steps.
  """
  use ExUnit.Case, async: true

  alias BezgelorData.PublicEvents, as: Data
  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.PublicEvent.Definitions

  @event 679
  @gather 4574
  @deal_objective 4476
  @timer_objective 4543
  @deal_mobile 68_238

  @player %{guid: 0x2000_0001, character_id: 1, name: "Shopper", class: 1, path: 0, level: 20}

  # The definition as the server reads it: the stations' lines from the data file, with the step order
  # the run plays (the order is the 679 definition's, driven by the run's own file).
  defp definition do
    Definitions.get(@event)
    |> Map.put(:sequence, [[@gather], [@deal_objective]])
    |> Map.put(:start, %{kind: :script})
  end

  defp started do
    {e, _out} = PublicEvent.new(Data.template(@event), definition(), 0)
    {e, _} = PublicEvent.join(e, @player, 0)
    e
  end

  # The group stands at the Gift Tower Center: the gather objective succeeds and the station opens.
  defp at_the_station do
    {e, _out} = PublicEvent.tick(started(), 1_000, %{@gather => 1})
    e
  end

  defp grab(e, n) do
    Enum.reduce(1..n, {e, []}, fn _, {e, out} ->
      {e, more} = PublicEvent.credit(e, @player.guid, {:activate, @deal_mobile, []}, 2_000)
      {e, out ++ more}
    end)
  end

  test "the data gives the station its credit, its timer and its frozen-deal rule" do
    d = Definitions.get(@event)

    assert %{activate: [@deal_mobile]} = d.credit[@deal_objective]
    assert %{spell4_id: 80_254, creatures: [@deal_mobile]} = d.abilities[@deal_objective]
    assert @timer_objective in d.alongside[@deal_objective]
    assert @timer_objective in d.succeed_with[@deal_objective]
    assert @timer_objective in d.may_fail
    assert @timer_objective in d.not_required
  end

  test "the gather opens the station: the count beside the two-minute goal" do
    e = at_the_station()

    assert e.objectives[@gather].status == :succeeded
    assert e.objectives[@deal_objective].status == :active
    assert PublicEvent.required(e.objectives[@deal_objective]) == 15
    # The timer opens with it and is not one of the steps the run waits for.
    assert e.objectives[@timer_objective].status == :active
    assert e.objectives[@timer_objective].def.failure_ms == 120_000
    assert e.status == :active
  end

  test "activating a Deal Mobile counts one deal, fifteen of them are the station" do
    e = at_the_station()
    assert PublicEvent.crediting(e, {:activate, @deal_mobile, []}) == [@deal_objective]

    {e, _} = grab(e, 1)
    assert e.objectives[@deal_objective].count == 1
    assert e.objectives[@deal_objective].status == :active

    {e, out} = grab(e, 14)
    assert e.objectives[@deal_objective].status == :succeeded
    assert e.objectives[@deal_objective].count == 15
    # In time: the two-minute goal succeeds with it rather than running out.
    assert e.objectives[@timer_objective].status == :succeeded
    assert Enum.any?(transitions(out), &match?({:objective, @timer_objective, :succeeded, _}, &1))
    # A member's contribution is counted.
    assert PublicEvent.contribution(e, @player.character_id) > 0
  end

  test "out of time: the two-minute goal fails and the count stays open for the run to end" do
    e = at_the_station()
    activated_at = e.objectives[@timer_objective].activated_at
    assert is_integer(activated_at)

    {e, out} = PublicEvent.tick(e, activated_at + 120_001, %{@gather => 1})
    assert e.objectives[@timer_objective].status == :failed
    assert Enum.any?(transitions(out), &match?({:objective, @timer_objective, :failed, _}, &1))
    # A goal that may fail does not fail the event by itself: the station's script ends it.
    assert e.status == :active
    assert e.objectives[@deal_objective].status == :active
  end

  test "the ability's cast on a Deal Mobile counts, on anything else it does not" do
    e = at_the_station()
    {e, _} = PublicEvent.ability_cast(e, @player.guid, 80_254, [@deal_mobile], 2_000)
    assert e.objectives[@deal_objective].count == 1

    {e, _} = PublicEvent.ability_cast(e, @player.guid, 80_254, [68_900], 2_100)
    assert e.objectives[@deal_objective].count == 1
    # A cast of another spell on a Deal Mobile counts nothing.
    {e, _} = PublicEvent.ability_cast(e, @player.guid, 1_817, [@deal_mobile], 2_200)
    assert e.objectives[@deal_objective].count == 1
    # And the shortcut the client files the bar under.
    assert PublicEvent.ability_cast?(e, 80_254)
  end

  defp transitions(out), do: for({:transition, t} <- out, do: t)
end
