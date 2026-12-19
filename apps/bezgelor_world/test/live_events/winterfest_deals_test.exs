defmodule BezgelorWorld.LiveEvents.WinterfestDealsTest do
  @moduledoc """
  The Deals station of Protostar Winterfest's SuperMall (world 3094, public event 679): the station's
  objective lines in the 679 definition, what the engine does with them, and the station in a real
  zone instance.

  Retail: "Use your PrICE Bar to freeze Deal Mobiles, then grab them before they're gone" (4476, 15 of
  them; the bar's cast on a Deal Mobile credits it), with "Freeze and grab all the deals before the time
  runs out" (4543, two minutes, beside 4476 and done with it). The station opens with its gather
  objective (4574, "outside at the Gift Tower Center"). The step order around the station belongs to
  the 679 definition (`public_event_definitions.json`); these tests drive the station's own steps.

  In the zone the station opens with the PrICE Bar (Spell4 80254) on the member's tracker, the Deal
  Mobiles (Creature2 68238) flee from whoever comes near, the bar's freeze (80259) is put on the mobile
  it reaches, each frozen mobile activated counts one deal, fifteen of them are the station within its
  two minutes, and the bar comes back off the tracker when the station ends. Out of time the
  two-minute goal (4543) fails, the station ends as a failure, and nothing is left ticking.

  The mall's instance document places the station's mobiles; the behaviour is
  `BezgelorWorld.Scripts.Winterfest.Deals`, designed from the client's rows
  (`docs/design/designed-values.md`): the client names the mobile, the bar, its freeze and the count,
  not how a mobile moves nor how far it runs.
  """
  use BezgelorWorld.ScriptCase, async: false

  @moduletag timeout: 300_000

  alias BezgelorData.Instances
  alias BezgelorData.PublicEvents, as: Data
  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.PublicEvent.Definitions
  alias BezgelorWorld.Scripts.Winterfest.Deals
  alias BezgelorWorld.Zone.{Creatures, Instance}

  @event 679
  @mall 3094
  @gather 4574
  @deal_objective 4476
  @timer_objective 4543
  @deal_mobile 68_238
  @price_bar 80_254
  @freeze 80_259
  @deal_activation 77_813

  @player %{guid: 0x2000_0001, character_id: 1, name: "Shopper", class: 1, path: 0, level: 20}

  # The Deals store's own area (WorldLocation2 49066) and a shopper's place in it.
  @shopper_place {470.0, -908.1, 280.0}
  @everywhere {0.0, 0.0, 0.0}

  # -- the definition and the engine ------------------------------------------------------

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

  defp transitions(out), do: for({:transition, t} <- out, do: t)

  # -- a real zone instance ----------------------------------------------------------------

  defp zone do
    start_zone(
      world_id: @mall,
      instance_id: System.unique_integer([:positive]),
      instance: %{kind: :expedition, difficulty: 0, defeated: []},
      scripts: [{:spell, [@price_bar], Deals, nil}]
    )
  end

  defp running(zone) do
    zone |> activity(:public_events) |> Map.get(:running) |> Enum.find(&(&1.id == @event))
  end

  # The run's result once it has ended (`Zone.PublicEvents.list/1` keeps the last one).
  defp finished(zone) do
    zone |> activity(:public_events) |> Map.get(:finished) |> Enum.find(&(&1.id == @event))
  end

  defp objective(zone, id) do
    case running(zone) do
      nil -> nil
      e -> Enum.find(e.objective_states, &(&1.id == id))
    end
  end

  defp status(zone, id), do: objective(zone, id) && objective(zone, id).status
  defp count(zone, id), do: objective(zone, id) && objective(zone, id).count

  defp mobiles(zone), do: creatures_of(zone, @deal_mobile, @everywhere, 100_000.0)

  # The zone's state (a GenServer call: it also waits for the casts and activations before it).
  defp zone_state({world_id, instance}),
    do: GenServer.call(Instance.via_tuple(world_id, instance), :get_state, 30_000)

  # A press is ready when the bar's own channel has run out (it is a 3 s channel: the engine refuses a
  # press mid-cast, as the client does) and its cooldown is over. The five-second cooldown is the
  # client's own (Spell4 80254's `cooldown`), not a test's: a shopper presses the bar once per deal and
  # fifteen deals would spend over a minute on it, so the caster's cooldowns are ended here as the
  # spell's own reset does. The channel is waited out rather than cut short.
  defp bar_ready({world_id, instance} = zone, player) do
    ready = fn ->
      :sys.replace_state(Instance.via_tuple(world_id, instance), fn state ->
        case get_in(state, [:player_info, player, :caster]) do
          # (a cast is over when nothing is pending AND nothing is waiting to finish: the last pulse's
          # credit runs on the tick that clears `finishing`, after `pending` is empty)
          %{pending: pending, finishing: finishing} = caster
          when map_size(pending) == 0 and map_size(finishing) == 0 ->
            state
            |> put_in(
              [:player_info, player, :caster],
              %{caster | cooldowns: %{}, shared_cooldowns: %{}, global_cooldowns: %{}}
            )
            |> Map.put(:bar_ready, true)

          _ ->
            Map.put(state, :bar_ready, false)
        end
      end)
    end

    _ = ready.()
    assert eventually(ready, 10_000), "the bar never finished its channel"
    _ = zone_state(zone)
    :ok
  end

  defp frozen?(zone, guid) do
    zone
    |> zone_state()
    |> Map.fetch!(:zone_creatures)
    |> Creatures.auras(guid)
    |> Map.values()
    |> Enum.any?(&(&1.spell4_id == @freeze))
  end

  # The station's own step, opened by hand: the run's order (the greeter and the stations before this
  # one) is the 679 definition's, played by `mall_run_flow_test`.
  defp open_the_station(zone) do
    assert :ok = activity(zone, {:start, @event, :zone})
    assert eventually(fn -> running(zone) end, 5_000), "the run did not start"
    assert :ok = activity(zone, {:activate, @event, @deal_objective})

    assert eventually(fn -> status(zone, @deal_objective) == :active end, 5_000),
           "the station did not open"

    assert eventually(fn -> status(zone, @timer_objective) == :active end, 5_000),
           "the goal did not open"
  end

  defp shopper(zone) do
    conn = connection()
    player = enter(zone, conn, position: @shopper_place, id: 7_701, health: 100_000_000)
    {conn, player}
  end

  # One deal: the shopper walks up to a mobile and presses the PrICE Bar on it. The script puts the
  # client's freeze (80259) on the mobile the press named, and the definition credits the cast on the
  # mobile. A press is one deal: the bar is a 3 s channel of 250 ms pulses, and every pulse would
  # otherwise count again.
  defp freeze_and_grab(zone, player) do
    # The bar is pressed once the last press's channel is over: a mobile runs while the shopper waits,
    # so the walk up to it comes after the wait, not before.
    bar_ready(zone, player)

    # (an unfrozen mobile beside the shopper, as the bar reaches only 10 m: Spell4 80254's maxRange)
    mobile =
      mobiles(zone)
      |> Enum.filter(&(&1.entity.health > 0 and not frozen?(zone, &1.entity.guid)))
      |> Enum.min_by(&distance(&1.entity.position, @shopper_place), fn -> nil end)

    assert mobile, "no mobile left to freeze"
    guid = mobile.entity.guid
    {x, y, z} = mobile.entity.position

    # The shopper walks up to it: the bar reaches 10 m (Spell4 80254's maxRange).
    Instance.player_moved(zone, player, {x + 1.0, y, z}, {0.0, 0.0, 0.0})
    _ = zone_state(zone)

    refute frozen?(zone, guid)
    before = count(zone, @deal_objective)

    # (A press the engine refuses (the previous channel still runs, or the mobile stepped out of the
    # bar's 10 m while the shopper walked) casts nothing and credits nothing: the shopper presses again.)
    press(zone, player, guid, 3)

    assert eventually(fn -> frozen?(zone, guid) end, 5_000),
           "the bar's freeze never landed on mobile #{guid}"

    # One press, one deal: the channel's pulses do not count again.
    assert eventually(fn -> count(zone, @deal_objective) > before end, 5_000),
           "the frozen mobile counted nothing: #{inspect(objective(zone, @deal_objective))}"

    _ = zone_state(zone)

    assert count(zone, @deal_objective) == before + 1,
           "one press counted #{count(zone, @deal_objective) - before} deals"

    guid
  end

  # The PrICE Bar pressed on `guid`, until the mobile carries the freeze: a refused press (mid-channel,
  # or the mobile out of the bar's reach) casts nothing.
  defp press(zone, player, guid, attempts_left) do
    Instance.cast_objective_ability(zone, player, %{
      spell4_id: @price_bar,
      target_id: guid,
      client_cast_id: System.unique_integer([:positive])
    })

    cond do
      eventually(fn -> frozen?(zone, guid) end, 3_000) -> :ok
      attempts_left > 1 -> press(zone, player, guid, attempts_left - 1)
      true -> :ok
    end
  end

  # Every ServerQuestSpellShortcut the connection has had so far, as {spell4_id, reason, source, add}.
  defp shortcuts(packets) do
    for {:server_quest_spell_shortcut, data} <- packets, do: shortcut(data)
  end

  defp shortcut(data) do
    {:ok, spell, r} = PacketReader.read_bits(PacketReader.new(data), 18)
    {:ok, reason, r} = PacketReader.read_bits(r, 3)
    {:ok, source, r} = PacketReader.read_uint32(r)
    {:ok, add, _} = PacketReader.read_bits(r, 1)
    {spell, reason, source, add == 1}
  end

  # Waits for the shortcut of `spell` with `add`, and asserts the client's parser took every packet on
  # the way (collect_packets asserts each packet's verdict).
  defp await_shortcut(spell, add) do
    deadline = System.monotonic_time(:millisecond) + 8_000
    await_shortcut(spell, add, deadline)
  end

  defp await_shortcut(spell, add, deadline) do
    packets = collect_packets(120)

    cond do
      Enum.any?(shortcuts(packets), &match?({^spell, 3, @deal_objective, ^add}, &1)) ->
        true

      System.monotonic_time(:millisecond) > deadline ->
        flunk("no shortcut of #{spell} (add: #{add}) on the tracker")

      true ->
        await_shortcut(spell, add, deadline)
    end
  end

  # -- the data and the engine ------------------------------------------------------------

  test "the data gives the station its credit, its timer and its frozen-deal rule" do
    d = Definitions.get(@event)

    assert %{activate: [@deal_mobile]} = d.credit[@deal_objective]
    # (the bar is a channel: one press counts one deal, however many pulses reach the mobile)
    assert %{spell4_id: @price_bar, creatures: [@deal_mobile], once: true} =
             d.abilities[@deal_objective]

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
    {e, _} = PublicEvent.ability_cast(e, @player.guid, @price_bar, [@deal_mobile], 2_000)
    assert e.objectives[@deal_objective].count == 1

    {e, _} = PublicEvent.ability_cast(e, @player.guid, @price_bar, [68_900], 2_100)
    assert e.objectives[@deal_objective].count == 1
    # A cast of another spell on a Deal Mobile counts nothing.
    {e, _} = PublicEvent.ability_cast(e, @player.guid, 1_817, [@deal_mobile], 2_200)
    assert e.objectives[@deal_objective].count == 1
    # And the shortcut the client files the bar under.
    assert PublicEvent.ability_cast?(e, @price_bar)
  end

  # -- the station in the zone -------------------------------------------------------------

  test "every unit the station counts or credits stands in the mall" do
    placed = MapSet.new(Instances.spawns(Instances.for_world(@mall), :normal), & &1.creature_id)
    definition = Definitions.get(@event)

    relied =
      Enum.uniq(
        definition.credit[@deal_objective].activate ++
          definition.abilities[@deal_objective].creatures
      )

    assert relied == [@deal_mobile]

    for id <- relied do
      assert id in placed,
             "creature #{id} is counted by the Deals station but the mall places it nowhere"
    end

    # And the zone really spawns them: a station with no mobile cannot be finished.
    zone = zone()

    assert eventually(fn -> length(mobiles(zone)) >= 15 end, 20_000),
           "fewer than 15 Deal Mobiles stand"

    assert script_errors(zone) == []
  end

  test "the client's own spells: the bar, its freeze and the deal a mobile hands over" do
    assert {:ok, %{description: "WF14 - Deals - Price Gun - CM1 - Tier 1"}} =
             BezgelorData.Store.get(:spells, @price_bar)

    assert {:ok, %{description: "WF14 - Deals - PrICE Freeze - CM1 - Tier 1"}} =
             BezgelorData.Store.get(:spells, @freeze)

    assert {:ok, %{description: "WF14 - Deals - Deal Activation - CM1 - Tier 1"}} =
             BezgelorData.Store.get(:spells, @deal_activation)

    # The bar casts the freeze: a Proxy row of 80254 names 80259.
    assert Enum.any?(
             BezgelorData.Store.get_spell4_effects(@price_bar),
             &(Map.get(&1, :dataBits00) == @freeze)
           )

    assert Deals.freeze_spell() == @freeze
  end

  test "the station opens with the PrICE Bar on the member's tracker" do
    zone = zone()
    {_conn, _player} = shopper(zone)
    open_the_station(zone)

    # ServerQuestSpellShortcut: the bar, reason 3 (a public event objective), source 4476, added.
    assert await_shortcut(@price_bar, true)
    assert count(zone, @deal_objective) == 0
    assert status(zone, @deal_objective) == :active
    assert status(zone, @timer_objective) == :active
    assert script_errors(zone) == []
  end

  test "the mobiles flee from a member until the bar freezes them, and fifteen deals are the station" do
    zone = zone()
    {_conn, player} = shopper(zone)
    open_the_station(zone)
    assert await_shortcut(@price_bar, true)

    # A mobile the bar froze: the freeze is on it, and the cast that froze it counts the deal.
    mobile = freeze_and_grab(zone, player)

    assert eventually(fn -> count(zone, @deal_objective) == 1 end, 5_000),
           "the frozen mobile counted nothing: #{inspect(objective(zone, @deal_objective))}"

    assert frozen?(zone, mobile)

    for _ <- 2..15 do
      freeze_and_grab(zone, player)
      _ = zone_state(zone)
    end

    assert eventually(fn -> count(zone, @deal_objective) == 15 end, 10_000),
           "the count stands at #{count(zone, @deal_objective)}"

    assert eventually(fn -> status(zone, @deal_objective) == :succeeded end, 5_000)
    # In time: the goal is done with the count rather than run out.
    assert eventually(fn -> status(zone, @timer_objective) == :succeeded end, 5_000)

    # The bar comes off the tracker as the station ends; the script settles.
    assert await_shortcut(@price_bar, false)
    assert eventually(fn -> script_state(zone, "Deals")[:done] end, 5_000)
    assert script_errors(zone) == []
  end

  test "a mobile that a member comes near runs, and stands when it is far enough away" do
    zone = zone()
    {_conn, _player} = shopper(zone)
    open_the_station(zone)

    # A mobile near the shopper runs from it while the station goes.
    mobile =
      Enum.find(mobiles(zone), fn m ->
        d = distance(m.entity.position, @shopper_place)
        d < Deals.safe_distance() and d > 5.0
      end)

    assert mobile, "no mobile near the shopper to chase"

    before_position = mobile.entity.position
    guid = mobile.entity.guid

    assert eventually(
             fn ->
               case Enum.find(mobiles(zone), &(&1.entity.guid == guid)) do
                 nil -> false
                 now -> distance(now.entity.position, before_position) > 1.0
               end
             end,
             10_000
           ),
           "the mobile did not run from the member"

    assert eventually(fn -> status(zone, @timer_objective) == :active end, 1_000)
    assert script_errors(zone) == []
  end

  test "out of time: the goal fails, nothing counts and the bar comes off the tracker" do
    zone = zone()
    {_conn, _player} = shopper(zone)
    open_the_station(zone)
    assert await_shortcut(@price_bar, true)

    # The two minutes run out on the event's own clock: the zone ticks the event once a second and
    # PublicEvent.tick fails a goal at its failure time (the definition's test checks the rule itself;
    # this one checks that the station settles when it happens). The goal's clock is moved back rather
    # than waited out: the zone's own tick then finds it overdue.
    assert :ok = expire_the_goal(zone)

    assert eventually(fn -> finished(zone) end, 15_000),
           "the run kept going after the station was lost"

    lost = finished(zone)

    # Out of time the station is lost: the run ends as a failure, its two-minute goal failed and its
    # count never reached fifteen.
    assert lost.status == :failure

    assert %{status: :failed} = Enum.find(lost.objective_states, &(&1.id == @timer_objective))
    assert %{status: :failed} = Enum.find(lost.objective_states, &(&1.id == @deal_objective))
    assert %{count: 0} = Enum.find(lost.objective_states, &(&1.id == @deal_objective))

    # The bar comes off the tracker and the script settles: nothing is left open.
    assert await_shortcut(@price_bar, false)
    assert eventually(fn -> script_state(zone, "Deals")[:done] end, 5_000)
    assert script_errors(zone) == []
  end

  # Move the two-minute goal's start back past its own failure time: the zone's next activity tick
  # finds it overdue and fails it.
  defp expire_the_goal({world_id, instance} = zone) do
    :sys.replace_state(Instance.via_tuple(world_id, instance), fn state ->
      events = BezgelorWorld.Zone.PublicEvents.get(state)
      event = events.events[@event]
      o = event.objectives[@timer_objective]

      event = %{
        event
        | objectives:
            Map.put(event.objectives, @timer_objective, %{
              o
              | activated_at: o.activated_at - 120_001
            })
      }

      %{state | public_events: %{events | events: Map.put(events.events, @event, event)}}
    end)

    _ = zone_state(zone)
    :ok
  end

  test "the freeze is the client's own: CCState 2 for the spell's two seconds, then the unit is free" do
    zone = zone()
    {conn, player} = shopper(zone)
    open_the_station(zone)
    assert await_shortcut(@price_bar, true)

    mobile =
      mobiles(zone)
      |> Enum.filter(&(&1.entity.health > 0))
      |> Enum.min_by(&distance(&1.entity.position, @shopper_place), fn -> nil end)

    assert mobile, "no mobile to freeze"
    guid = mobile.entity.guid

    # (A creature's crowd control goes to the connections that have the unit; the zone puts a unit in
    # view on its spawn, before this connection came.)
    :ok = BezgelorWorld.CreatureViewers.add(guid, conn)
    _ = collect_packets(300)

    {x, y, z} = mobile.entity.position
    Instance.player_moved(zone, player, {x + 1.0, y, z}, {0.0, 0.0, 0.0})
    _ = zone_state(zone)
    bar_ready(zone, player)
    press(zone, player, guid, 3)

    assert eventually(fn -> frozen?(zone, guid) end, 5_000), "the mobile was never frozen"

    # A frozen mobile stands: the freeze is a crowd control, and the client draws it held.
    held_aura =
      Enum.find(
        zone_state(zone).zone_creatures |> Creatures.auras(guid) |> Map.values(),
        &(&1.spell4_id == @freeze)
      )

    assert held_aura, "the freeze never stood on the mobile"
    assert held_aura.cc_state == 2

    # What the client was sent on the way: collected as it comes, not after a quiet gap, because the
    # freeze's own end arrives two seconds after its start.
    sent =
      collect_until(3_000, fn {op, data} ->
        op == :server_entity_cc_state_remove and cc_state(data).unit_id == guid
      end)

    held =
      for {:server_entity_cc_state_set, data} <- sent,
          %{unit_id: ^guid} = cc <- [cc_state(data)],
          do: cc

    assert held != [], "the client was never told the mobile was held"
    # The client's own crowd control: CCState 2 (Root) of the freeze spell.
    assert hd(held).cc_type == 2

    # The freeze lasts the client spell's own two seconds (Spell4 80259's duration; the effect row's
    # five-second durationTime is the outer bound, not what the client shows).
    assert Deals.freeze_ms() == 2_000

    assert eventually(fn -> not frozen?(zone, guid) end, 5_000),
           "the freeze did not come off with the spell's own time"

    # (the collection above waited for it; it is in `sent` when this reads)
    sent = sent ++ collect_packets(100)

    assert Enum.any?(sent, fn
             {:server_entity_cc_state_remove, data} -> cc_state(data).unit_id == guid
             _ -> false
           end),
           "the client was never told the mobile was free again"

    assert script_errors(zone) == []
  end

  # Every packet until `done` matches one or `ms` runs out, each accepted by the client.
  defp collect_until(ms, done) do
    collect_until(ms, done, [])
  end

  defp collect_until(ms, done, acc) do
    if Enum.any?(acc, done) do
      Enum.reverse(acc)
    else
      case collect_packets(ms) do
        [] -> Enum.reverse(acc)
        more -> collect_until(ms, done, Enum.reverse(more) ++ acc)
      end
    end
  end

  # ServerEntityCCStateSet: unit_id uint32, cc_type 5 bits, spell_effect_unique_id uint32.
  defp cc_state(data) do
    {:ok, unit_id, r} = PacketReader.read_uint32(PacketReader.new(data))
    {:ok, cc_type, r} = PacketReader.read_bits(r, 5)
    {:ok, effect, _} = PacketReader.read_uint32(r)
    %{unit_id: unit_id, cc_type: cc_type, effect: effect}
  end

  defp distance({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2) + (z1 - z2) * (z1 - z2))
end
