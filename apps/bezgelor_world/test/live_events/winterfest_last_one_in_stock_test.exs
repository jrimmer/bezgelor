defmodule BezgelorWorld.LiveEvents.WinterfestLastOneInStockTest do
  @moduledoc """
  "Last One in Stock" (public event 679, world 3094): one player carries the last
  Giggle-Me-Gaffo plushie from the showroom, frenzied shoppers chase the carrier, and the
  station is won when its 260 s countdown ends with the plushie still in a player's hands.

  The station's objectives are the client's rows:

    * 4618 (ParticipantsInTriggerVolume) - gather in front of the showroom;
    * 5121 (TimedWin, 15 s, optional) - prepare yourself;
    * 4481 (TimedWin, 260 s) - protect the last one in stock;
    * 4645 (Script, 1, optional) - keep possession of the Giggle-Me-Gaffo;
    * 5122 (Script, 5, optional) - drive off other shoppers.

  `BezgelorWorld.Scripts.Winterfest.LastOneInStock` runs the station: the carrier holds the plushie
  (Spell4 83400, the client's own action-bar spell for the station), the station's shoppers chase
  them, a shopper that reaches them takes the plushie back, and the goal 4481 fails when the
  plushie is lost. A plushie nobody holds is lost as well, so the engine's 260 s TimedWin only ever
  succeeds with the plushie in a member's hands. The station's chosen values are written down in
  `docs/design/designed-values.md` ("The Last One in Stock station").

  The run-driving tests use the mall instance's own spawns (the plushie and the two shoppers) and
  the station's script bound to the public event, as the world binds it.
  """
  use BezgelorWorld.ScriptCase, async: false

  import BezgelorWorld.ShiphandHelpers, only: [kill_all: 2]

  alias BezgelorData.Instances
  alias BezgelorData.PublicEvents, as: Data
  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.PublicEvent.Definitions
  alias BezgelorWorld.Zone.Instance

  @mall 3094
  @event 679
  # The station's own objectives, and the mall's last step after it.
  @gather 4618
  @last 4577
  @prepare 5121
  @protect 4481
  @possession 4645
  @drive_off 5122
  # The showroom display the plushie stands on, the units that carry it and take it back, and the mall's
  # last step, which a lost station now makes reachable.
  @showroom {434.299, -882.125, 390.853}
  @plushie 68_308
  @shoppers [68_868, 68_869]
  @finale_units [68_922]

  @script BezgelorWorld.Scripts.Winterfest.LastOneInStock

  @player %{guid: 0x2000_0001, character_id: 1, name: "Shopper", class: 1, path: 0, level: 20}

  # The station in a real zone: the mall's own instance and spawns, the map script that starts the run,
  # and the station's script bound to the event. The run's sequence is the station's own two steps and
  # the mall's last one (`run_definition/0`), so a test does not play the other fifteen stations.
  defp zone(instance_id) do
    start_zone(
      world_id: @mall,
      instance_id: instance_id,
      public_events: [run_definition()],
      scripts: [
        {:map, [@mall], BezgelorWorld.Scripts.ProtostarWinterfestMapScript, nil},
        {:public_event, [@event], @script, nil}
      ],
      instance: %{kind: :expedition, difficulty: 0, defeated: []}
    )
  end

  defp run_definition,
    do: Definitions.get(@event) |> Map.put(:sequence, [[@gather], [@protect], [@last]])

  defp running(zone) do
    zone |> activity(:public_events) |> Map.get(:running) |> Enum.find(&(&1.id == @event))
  end

  defp objective(zone, id) do
    case running(zone) do
      nil -> nil
      e -> Enum.find(e.objective_states, &(&1.id == id))
    end
  end

  # Put the run at the station: arriving starts event 679 at the station's own gather, which completes
  # with the member standing in its area (12 m round the display), and the 260 s goal 4481 opens.
  defp at_station(zone, conn, position) do
    player = enter(zone, conn, position: position, character: [level: 20])

    assert eventually(fn -> match?(%{status: :active}, objective(zone, @gather)) end, 5_000) ||
             flunk("the station's gather did not open: #{inspect(running(zone))}")

    assert eventually(fn -> match?(%{status: :active}, objective(zone, @protect)) end, 10_000) ||
             flunk("the station did not open: #{inspect(running(zone))}")

    player
  end

  test "every unit the station relies on stands in the mall, in the station's own area" do
    spawns = Instances.spawns(Instances.for_world(@mall), :normal)
    placed = MapSet.new(spawns, & &1.creature_id)

    for id <- [@plushie | @shoppers] ++ @finale_units, do: assert(id in placed, "creature #{id}")

    {:ok, area} = BezgelorData.get_world_location(51_216)
    centre = {area.position0 / 1, area.position1 / 1, area.position2 / 1}

    shoppers = for spawn <- spawns, spawn.creature_id in @shoppers, do: spawn

    assert length(shoppers) == length(@shoppers)

    for spawn <- shoppers do
      {x, y, z} =
        case spawn.position do
          {a, b, c} -> {a, b, c}
          [a, b, c] -> {a, b, c}
        end

      assert :math.sqrt(
               :math.pow(x - elem(centre, 0), 2) + :math.pow(y - elem(centre, 1), 2) +
                 :math.pow(z - elem(centre, 2), 2)
             ) <= area.radius,
             "creature #{spawn.creature_id} stands outside the station's area"
    end

    # Every unit the station places is drawn as itself: the ids the client is sent are rows of the
    # creature's own groups, never the group id (another creature's model and outfit).
    for spawn <- spawns, spawn.creature_id in [@plushie | @shoppers], do: assert_spawn_look(spawn)

    # The run's last step, which a lost station now lets the group reach, needs its own units: the kill of
    # 68922 is what 4577 counts.
    assert Map.get(Definitions.get(@event).credit, @last, %{})[:kill] == @finale_units
  end

  test "the station's steps, its failure and its reward rule are written in the definition" do
    definition = Definitions.get(@event)
    steps = List.flatten(definition.sequence)

    assert @gather in steps and @protect in steps
    assert Enum.find_index(steps, &(&1 == @gather)) < Enum.find_index(steps, &(&1 == @protect))

    # The goals that open beside the station's own step, and stay optional.
    assert @possession in Map.get(definition.alongside, @protect, [])
    assert @prepare in Map.get(definition.alongside, @protect, [])
    assert @drive_off in Map.get(definition.alongside, @protect, [])

    # The station's goal may be lost without failing the mall run, and is not skipped by it.
    refute @protect in definition.not_required
    assert @protect in definition.may_fail
    for id <- [@prepare, @drive_off], do: assert(id in definition.not_required)

    # The station's reward depends only on its gating objective 4481 with 4645: the possession goal
    # succeeds with it, and the optional goals (5121, 5122) change no reward.
    assert @possession in Map.get(definition.succeed_with, @protect, [])
    assert Map.get(definition.credit, @drive_off, %{})[:kill] == @shoppers
    assert Map.get(definition.credit, @possession, %{})[:carry] == [@plushie]

    for optional <- [@prepare, @drive_off],
        do: refute(optional in Map.get(definition.succeed_with, @protect, []))
  end

  test "the win is the client's 260 s TimedWin, with the possession goal succeeding with it" do
    {e, _out} = PublicEvent.new(Data.template(@event), run_definition(), 0)
    {e, _out} = PublicEvent.join(e, @player, 0)

    # The gather at the showroom opens the station's own step.
    {e, _out} = PublicEvent.tick(e, 1_000, %{@gather => 1})
    activated_at = e.objectives[@protect].activated_at

    assert e.objectives[@protect].status == :active
    assert e.objectives[@protect].def.failure_ms == 260_000
    # The station's optional goals open with it; none of them is a step the run waits for.
    assert e.objectives[@possession].status == :active
    assert e.objectives[@prepare].status == :active
    assert e.objectives[@drive_off].status == :active

    {e, out} = PublicEvent.tick(e, activated_at + 260_001, %{@gather => 1})

    assert e.objectives[@protect].status == :succeeded
    assert e.objectives[@possession].status == :succeeded
    assert Enum.any?(transitions(out), &match?({:objective, @possession, :succeeded, _}, &1))
    assert e.status == :active
  end

  test "a station's goal lost does not fail the mall run, which goes on to its last step" do
    {e, _out} = PublicEvent.new(Data.template(@event), run_definition(), 0)
    {e, _out} = PublicEvent.join(e, @player, 0)
    {e, _out} = PublicEvent.tick(e, 1_000, %{@gather => 1})
    assert e.objectives[@protect].status == :active
    assert e.objectives[@last].status == :inactive

    {e, out} = PublicEvent.fail(e, @protect, 2_000)

    assert e.objectives[@protect].status == :failed
    assert Enum.any?(transitions(out), &match?({:objective, @protect, :failed, _}, &1))

    # Listed in `may_fail`: the other stations' steps are still to come, so the run goes on. A step whose
    # objective the definition marks `may_fail` is done when that objective fails, so the mall's last step
    # opens rather than the run standing still until it is reset.
    assert e.status == :active
    assert e.objectives[@last].status == :active
    assert Enum.any?(transitions(out), &match?({:objective, @last, :active, _}, &1))
  end

  test "the values the station's script uses are chosen ones" do
    assert @script.carry_spell() == 83_400
    assert @script.plushie() == @plushie
    assert @script.shoppers() == @shoppers
    assert @script.possession() == @possession
    assert @script.take_range() > 0
    assert @script.steal_range() > 0
    assert @script.steal_range() < @script.take_range()
    assert @script.shopper_speed() > 0
  end

  test "the station keeps ticking while it is closed, so it wakes when its goal opens" do
    zone = zone(4_307)
    conn = connection()

    # Away from the showroom: the station's gather is open and nowhere near done, so the station's goal
    # 4481 is closed and stays closed.
    enter(zone, conn, position: {200.0, -880.0, 200.0}, character: [level: 20])

    assert eventually(fn -> match?(%{status: :active}, objective(zone, @gather)) end, 5_000)
    assert %{status: :inactive} = objective(zone, @protect)

    # The script's 1 s timer is re-armed every time it fires, closed station or not.
    refute List.wrap(script(zone, script_name()).timers) == []

    Process.sleep(2_500)

    assert :tick in List.wrap(script(zone, script_name()).timers)
    assert script_errors(zone) == []
  end

  test "the gather at the showroom hands the last plushie to a member, who carries it" do
    zone = zone(4_302)
    conn = connection()
    player = at_station(zone, conn, @showroom)

    assert eventually(fn -> match?(%{status: :active}, objective(zone, @protect)) end, 5_000)
    # The station's own second: the member at the display takes the plushie.
    assert eventually(
             fn -> match?(%{carrier: ^player}, script_state(zone, script_name())) end,
             5_000
           ) ||
             flunk("nobody carries the plushie: #{inspect(script_state(zone, script_name()))}")

    # Taking it counts the possession goal, which is credited for display only.
    assert eventually(
             fn -> match?(%{status: :succeeded}, objective(zone, @possession)) end,
             5_000
           )

    assert script_errors(zone) == []
  end

  test "a shopper that reaches the carrier takes the plushie back and the station is lost" do
    zone = zone(4_303)
    conn = connection()
    player = at_station(zone, conn, @showroom)

    assert eventually(
             fn -> match?(%{carrier: ^player}, script_state(zone, script_name())) end,
             5_000
           )

    # The station's shoppers chase the carrier at their own pace and take the plushie back.
    assert eventually(fn -> match?(%{status: :failed}, objective(zone, @protect)) end, 15_000) ||
             flunk(
               "the shoppers never reached the carrier: #{inspect(objective(zone, @protect))}"
             )

    assert %{carrier: nil} = script_state(zone, script_name())
    # It may fail: the mall run goes on to its last step.
    assert %{status: :active} = running(zone)

    assert eventually(fn -> match?(%{status: :active}, objective(zone, @last)) end, 5_000) ||
             flunk("the run did not move on to its last step: #{inspect(running(zone))}")

    assert script_errors(zone) == []
  end

  test "the last one in stock is lost when nobody holds it" do
    zone = zone(4_304)
    conn = connection()

    # Inside the gather area (12 m round the display), but out of reach of the plushie: nobody takes
    # it, so the station cannot be held to its 260 s and is lost.
    _player = at_station(zone, conn, {444.299, -882.125, 390.853})
    rewind_unheld(zone)

    assert eventually(fn -> match?(%{status: :failed}, objective(zone, @protect)) end, 10_000) ||
             flunk("the station waited without a carrier: #{inspect(objective(zone, @protect))}")

    assert %{carrier: nil} = script_state(zone, script_name())
    # It may fail: the mall run goes on.
    assert %{status: :active} = running(zone)

    assert eventually(fn -> match?(%{status: :active}, objective(zone, @last)) end, 5_000) ||
             flunk("the run did not move on to its last step: #{inspect(running(zone))}")

    assert script_errors(zone) == []
  end

  test "a shopper driven off is replaced, so the optional five can be driven off" do
    zone = zone(4_306)
    conn = connection()
    _player = at_station(zone, conn, {444.299, -882.125, 390.853})

    assert eventually(fn -> match?(%{status: :active}, objective(zone, @drive_off)) end, 5_000)
    assert length(creatures_of(zone, hd(@shoppers), {0.0, 0.0, 0.0}, 100_000.0)) == 1

    # Driving one off counts on 5122; the station sends another in, so the goal of 5 can be reached.
    kill_all(zone, hd(@shoppers))

    assert eventually(fn -> match?(%{count: 1}, objective(zone, @drive_off)) end, 5_000) ||
             flunk("the kill did not count: #{inspect(objective(zone, @drive_off))}")

    assert eventually(
             fn -> length(creatures_of(zone, hd(@shoppers), {0.0, 0.0, 0.0}, 100_000.0)) == 1 end,
             5_000
           ) ||
             flunk("the shopper was not replaced")

    assert script_errors(zone) == []
  end

  test "a shopper driven off while the station is still closed is sent in again" do
    zone = zone(4_308)
    conn = connection()

    # Away from the showroom: the station's gather is open and the station itself stays closed.
    enter(zone, conn, position: {200.0, -880.0, 200.0}, character: [level: 20])

    assert eventually(fn -> match?(%{status: :active}, objective(zone, @gather)) end, 5_000)
    assert %{status: :inactive} = objective(zone, @protect)
    assert alive_shoppers(zone, hd(@shoppers)) == 1

    # A group that clears the showroom before the station opens still finds a shopper there: the station
    # keeps the place stocked, so the optional five of 5122 can be driven off once it opens.
    kill_all(zone, hd(@shoppers))
    assert eventually(fn -> alive_shoppers(zone, hd(@shoppers)) == 0 end, 5_000)

    assert eventually(fn -> alive_shoppers(zone, hd(@shoppers)) == 1 end, 10_000) ||
             flunk("the shopper was not sent in again while the station was closed")

    # The other one still stands: the place is stocked as the mall places it.
    assert alive_shoppers(zone, List.last(@shoppers)) == 1
    assert script_errors(zone) == []
  end

  test "held at the end: the station wins with the plushie in hand and the run moves on" do
    zone = zone(4_305)
    conn = connection()
    player = at_station(zone, conn, @showroom)

    assert eventually(
             fn -> match?(%{carrier: ^player}, script_state(zone, script_name())) end,
             5_000
           )

    # The station's 260 s run out with the carrier still holding the plushie.
    kill_all(zone, @shoppers)
    rewind(zone, @protect, 260_000)

    assert eventually(fn -> match?(%{status: :succeeded}, objective(zone, @protect)) end, 5_000) ||
             flunk("the station did not win: #{inspect(objective(zone, @protect))}")

    assert %{status: :succeeded} = objective(zone, @possession)
    # The step after the station is the mall's last one.
    assert eventually(fn -> match?(%{status: :active}, objective(zone, @last)) end, 5_000)
    assert script_errors(zone) == []
  end

  # How many live shoppers of a Creature2 id stand in the zone (a corpse is not one).
  defp alive_shoppers(zone, creature_id) do
    zone
    |> creatures_of(creature_id, {0.0, 0.0, 0.0}, 100_000.0)
    |> Enum.count(&(&1.ai.state != :dead))
  end

  # The station's script as the zone names it.
  defp script_name do
    @script.__script__().name
  end

  # What the client is sent for a spawn's look: ServerEntityCreate carries the spawn's `display_info` and
  # `outfit_info` as they stand (`zone/creatures.ex`), so each must be a row of the creature's own group.
  defp assert_spawn_look(spawn) do
    {:ok, creature} = BezgelorData.get_creature(spawn.creature_id)

    {:ok, %{entries: displays}} =
      BezgelorData.Store.get(:creature_display_groups, creature.display_group_id)

    assert spawn.display_info in Enum.map(displays, &hd/1),
           "spawn #{spawn.id} (creature #{spawn.creature_id}) sends display_info #{inspect(spawn.display_info)}, " <>
             "which is not an entry of its display group #{creature.display_group_id}"

    if is_integer(spawn.outfit_info) and spawn.outfit_info > 0 do
      {:ok, %{entries: outfits}} =
        BezgelorData.Store.get(:creature_outfit_groups, creature.outfit_group_id)

      assert spawn.outfit_info in Enum.map(outfits, &hd/1),
             "spawn #{spawn.id} (creature #{spawn.creature_id}) sends outfit_info #{inspect(spawn.outfit_info)}, " <>
               "which is not an entry of its outfit group #{creature.outfit_group_id}"
    end
  end

  # Move the station's "nobody has taken the plushie" clock back, so its grace has run out (a test does
  # not wait 30 s).
  defp rewind_unheld({world_id, instance_id}) do
    via = Instance.via_tuple(world_id, instance_id)

    :sys.replace_state(via, fn state ->
      key = Enum.find(Map.keys(state.scripts.instances), &match?({:public_event, @event, _}, &1))
      script = state.scripts.instances[key]

      put_in(
        state.scripts.instances[key].state.unheld_since,
        (script.state.unheld_since || 0) - 2 * @script.take_grace_ms()
      )
    end)
  end

  # Move an active objective's start back, so its timer has run out (a test does not wait 260 s).
  defp rewind({world_id, instance_id}, objective_id, ms) do
    via = Instance.via_tuple(world_id, instance_id)

    :sys.replace_state(via, fn state ->
      update_in(state.public_events.events[@event].objectives[objective_id], fn o ->
        %{o | activated_at: o.activated_at - ms}
      end)
    end)
  end

  defp transitions(out), do: for({:transition, t} <- out, do: t)
end
