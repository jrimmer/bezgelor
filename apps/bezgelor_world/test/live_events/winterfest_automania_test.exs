defmodule BezgelorWorld.LiveEvents.WinterfestAutoManiaTest do
  @moduledoc """
  The AutoMania station of Protostar Winterfest's SuperMall (public event 679, world 3094): the store
  as the instance places it, the station's lines in the mall's data, and what the engine does with
  them.

  Retail: "Checkout and examine all the mount displays before the time runs out" (4527, 210 s), at
  the upstairs AutoMania store, where the group gathers inside (4526), examines the eighteen mount
  displays (4568, "Examine the mount displays while avoiding the Salesbots and Helperbots") and the
  Chua mount display in particular (5102), while the Salesbots and Helperbots roam and attack ("Don't
  die from the Salesbots and Helperbots", 4525, optional). The displays' TargetGroup 12429 is the
  credit rule: an activation of one of them counts.

  The step order belongs to the 679 definition (`public_event_definitions.json`); these tests drive
  the station's own steps. The units the station counts and the ones that attack the group stand in
  `instances/protostar-supermall.json`; a unit the world never places makes the station impossible.
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Instances
  alias BezgelorData.PublicEvents, as: Data
  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.PublicEvent.Definitions

  @event 679
  @mall 3094

  # The station's own objectives: the gather inside the store, the eighteen displays and the Chua
  # display, the 210 s gate and the optional "don't die".
  @gather 4526
  @step 4537
  @displays 4568
  @chua_display 5102
  @gate 4527
  @no_deaths 4525

  # The store's units: the gather marker, the displays (TargetGroup 12429) and the bots.
  @marker 68_270
  @display_ids [68_507, 68_508, 68_509, 68_510, 68_511, 68_513]
  @chua 68_509
  @salesbots [68_266, 72_461, 72_464, 72_468]
  @helperbot 68_286
  @bots @salesbots ++ [@helperbot]

  @player %{guid: 0x2000_0001, character_id: 1, name: "Shopper", class: 1, path: 0, level: 20}

  # The definition as the server reads it, with the step order the station plays (the order is the
  # 679 definition's, driven by the run's own file).
  defp definition do
    Definitions.get(@event)
    |> Map.put(:sequence, [[@gather], [@displays]])
    |> Map.put(:start, %{kind: :script})
  end

  defp started do
    {e, _out} = PublicEvent.new(Data.template(@event), definition(), 0)
    {e, _} = PublicEvent.join(e, @player, 0)
    e
  end

  # The group stands at the marker inside the store: the gather succeeds and the station opens.
  defp at_the_station do
    {e, _out} = PublicEvent.tick(started(), 1_000, %{@gather => 1})
    e
  end

  defp examine(e, creature_id, n) do
    Enum.reduce(1..n, {e, []}, fn _, {e, out} ->
      {e, more} = PublicEvent.credit(e, @player.guid, {:activate, creature_id, [12_429]}, 2_000)
      {e, out ++ more}
    end)
  end

  # -- the store as the instance places it ------------------------------------------------

  defp spawns, do: Instances.spawns(Instances.for_world(@mall), :normal)

  defp placed(creature_id), do: Enum.filter(spawns(), &(&1.creature_id == creature_id))

  test "the store places the eighteen mount displays the station counts, the Chua display among them" do
    displays = for s <- spawns(), s.creature_id in @display_ids, do: s

    assert length(displays) == 18,
           "the store places #{length(displays)} mount displays, the objective counts 18"

    # Every placed display is one the client's TargetGroup credits.
    assert Enum.all?(displays, &(&1.creature_id in @display_ids))
    assert Enum.all?(displays, &(BezgelorWorld.Quest.Relations.target_groups(&1.creature_id) == [12_429]))

    # The Chua display is one of them, once.
    assert length(placed(@chua)) == 1
  end

  test "the gather marker and the roaming bots stand in the store, and the bots are friendly by default" do
    marker = placed(@marker)
    assert length(marker) == 1
    {x, _y, z} = hd(marker).position
    assert_in_delta x, 581.6, 1.0
    assert_in_delta z, 446.1, 1.0

    for id <- @bots do
      spawns = placed(id)
      assert length(spawns) == 1, "creature #{id} stands #{length(spawns)} times in the mall"

      # The station makes them hostile while it runs (the script); standing in the mall at large they
      # are Friendly To All (219), so no other station of the run is attacked.
      assert hd(spawns).faction1 == 219
      assert hd(spawns).faction2 == 219

      {x, _y, z} = hd(spawns).position
      assert_in_delta(x, 581.6, 25.0)
      assert_in_delta(z, 446.1, 25.0)
    end
  end

  test "the display's own TargetGroup is the credit rule: no other unit counts" do
    refute BezgelorWorld.Quest.Relations.target_groups(68_238) == [12_429]
    assert BezgelorWorld.Quest.Relations.target_groups(@chua) == [12_429]
  end

  # -- the station's lines in the 679 definition ------------------------------------------

  test "the data opens the store with the AutoMania step and its displays with the gather" do
    d = Definitions.get(@event)

    assert @gather in Map.get(d.alongside, @step, [])
    assert @displays in Map.get(d.alongside, @gather, [])
    assert @chua_display in Map.get(d.alongside, @gather, [])
    assert @gate in Map.get(d.alongside, @gather, [])
    assert @no_deaths in Map.get(d.alongside, @gather, [])
  end

  test "the data closes the station's gate and its optional with the display count" do
    d = Definitions.get(@event)

    assert @gate in Map.get(d.succeed_with, @displays, [])
    assert @no_deaths in Map.get(d.succeed_with, @displays, [])
    assert @gate in d.may_fail
    assert @no_deaths in d.may_fail
    assert @gate in d.not_required
    assert @no_deaths in d.not_required
  end

  test "the client gives the station its 210-second gate beside the display count" do
    template = Data.template(@event)
    gate = Enum.find(template.objectives, &(&1.id == @gate))
    displays = Enum.find(template.objectives, &(&1.id == @displays))

    assert gate.type == :script
    assert gate.failure_ms == 210_000
    assert gate.category == :optional
    assert displays.type == :activate_target_group
    assert displays.object_id == 12_429
    assert displays.count == 18
    assert displays.category == :main
  end

  # -- what the engine does with them ----------------------------------------------------

  test "the gather opens the station: the display count, the Chua display and the 210-second gate" do
    e = at_the_station()

    assert e.objectives[@gather].status == :succeeded
    assert e.objectives[@displays].status == :active
    assert PublicEvent.required(e.objectives[@displays]) == 18
    assert e.objectives[@chua_display].status == :active
    assert PublicEvent.required(e.objectives[@chua_display]) == 1

    # The gate and the optional open with the station; the gate is not a step the run waits for.
    assert e.objectives[@gate].status == :active
    assert e.objectives[@gate].def.failure_ms == 210_000
    assert e.objectives[@no_deaths].status == :active
    assert e.status == :active
  end

  test "activating a display counts one; eighteen of them are the station, in time" do
    e = at_the_station()
    assert PublicEvent.crediting(e, {:activate, @chua, [12_429]}) == [@displays, @chua_display]

    {e, _} = examine(e, 68_507, 1)
    assert e.objectives[@displays].count == 1
    assert e.objectives[@displays].status == :active
    # (an examine of a display that is not the Chua's leaves its own step open)
    assert e.objectives[@chua_display].status == :active

    {e, out} = examine(e, 68_507, 17)
    assert e.objectives[@displays].status == :succeeded
    assert e.objectives[@displays].count == 18
    # In time: the gate and the optional close with it rather than running out.
    assert e.objectives[@gate].status == :succeeded
    assert e.objectives[@no_deaths].status == :succeeded
    assert Enum.any?(transitions(out), &match?({:objective, @gate, :succeeded, _}, &1))
    assert PublicEvent.contribution(e, @player.character_id) > 0
  end

  test "the Chua display is its own step: examining it once is enough, and the store counts it too" do
    e = at_the_station()

    {e, out} = examine(e, @chua, 1)
    assert e.objectives[@displays].count == 1
    assert e.objectives[@chua_display].status == :succeeded
    assert Enum.any?(transitions(out), &match?({:objective, @chua_display, :succeeded, _}, &1))
    # Its own step done is not the station: the eighteen displays still stand.
    assert e.objectives[@gate].status == :active
  end

  test "out of time: the 210-second gate fails and the display count stays open for the run" do
    e = at_the_station()
    activated_at = e.objectives[@gate].activated_at
    assert is_integer(activated_at)

    {e, out} = PublicEvent.tick(e, activated_at + 210_001, %{@gather => 1})
    assert e.objectives[@gate].status == :failed
    assert Enum.any?(transitions(out), &match?({:objective, @gate, :failed, _}, &1))
    # A goal that may fail does not fail the event by itself.
    assert e.status == :active
    assert e.objectives[@displays].status == :active
  end

  defp transitions(out), do: for({:transition, t} <- out, do: t)
end
