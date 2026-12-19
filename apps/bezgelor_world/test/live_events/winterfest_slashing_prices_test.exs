defmodule BezgelorWorld.LiveEvents.WinterfestSlashingPricesTest do
  @moduledoc """
  The Slashing Prices station of Protostar Winterfest's SuperMall (world 3094, public event 679): the
  station's objective lines in the 679 definition, and the station in a real zone instance.

  Retail: "Reprogram corrupted Protostar Price Bots before they drop prices too low" (4480, 15 of
  them, with the client's reprogramming Spell4 78051 on the pricing bots, Creature2 68863), beside
  "Reprogram the bots before they do damage to Protostar's profits" (4646, five minutes) and "Save
  Protostar Store Employees near Corrupted Bots by reprogramming them" (4647, five battlebots,
  Creature2 68831, 210 s). The station opens with its gather objective (4616, "in front of the
  Slashing Prices store").

  Designed (`BezgelorWorld.Scripts.Winterfest.SlashingPrices`,
  `docs/design/designed-values.md`): each corrupted bot that is still unreprogrammed drops prices
  every ten seconds, and one it zaps beside it carries the client's own Bot Hazard (Spell4 78060);
  when the bots have dropped prices two hundred times the profits are ruined and the station is lost;
  out of time the five-minute goal (4646) fails and the script fails the station's count (4480), as
  the Deals station does.
  """
  use BezgelorWorld.ScriptCase, async: false

  @moduletag timeout: 300_000

  alias BezgelorData.Instances
  alias BezgelorData.PublicEvents, as: Data
  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.PublicEvent.Definitions
  alias BezgelorWorld.Scripts.Winterfest.SlashingPrices
  alias BezgelorWorld.Zone.{Creatures, Instance}

  @event 679
  @mall 3094
  @gather 4616
  @reprogram 4480
  @timer 4646
  @employees 4647
  @pricing_bot 68_863
  @battlebot 68_831
  @reprogram_spell 78_051
  @hazard 78_060

  @player %{guid: 0x2000_0001, character_id: 1, name: "Shopper", class: 1, path: 0, level: 20}

  # The Slashing Prices area (WorldLocation2 51214) and a shopper's place in it.
  @shopper_place {254.4, -863.2, 423.2}
  @everywhere {0.0, 0.0, 0.0}

  # -- the definition and the data ---------------------------------------------------------

  defp definition do
    Definitions.get(@event)
    |> Map.put(:sequence, [[@gather], [@reprogram]])
    |> Map.put(:start, %{kind: :script})
  end

  defp started do
    {e, _out} = PublicEvent.new(Data.template(@event), definition(), 0)
    {e, _} = PublicEvent.join(e, @player, 0)
    e
  end

  defp at_the_station do
    {e, _out} = PublicEvent.tick(started(), 1_000, %{@gather => 1})
    e
  end

  defp transitions(out), do: for({:transition, t} <- out, do: t)

  test "the data gives the station its abilities and its timers" do
    d = Definitions.get(@event)

    # The client's reprogramming spell, on the pricing bots and on the battlebots whose employees
    # 4647 saves.
    assert %{spell4_id: @reprogram_spell, creatures: [@pricing_bot]} = d.abilities[@reprogram]
    assert %{spell4_id: @reprogram_spell, creatures: [@battlebot]} = d.abilities[@employees]

    # Both goals run beside the station's count; both are optional and may be lost.
    assert @timer in d.alongside[@reprogram] and @employees in d.alongside[@reprogram]
    assert @timer in d.may_fail and @timer in d.not_required
    assert @employees in d.may_fail and @employees in d.not_required
  end

  test "the gather opens the count and its two goals" do
    e = at_the_station()

    assert e.objectives[@gather].status == :succeeded
    assert e.objectives[@reprogram].status == :active
    assert PublicEvent.required(e.objectives[@reprogram]) == 15
    assert e.objectives[@timer].status == :active
    assert e.objectives[@timer].def.failure_ms == 300_000
    assert e.objectives[@employees].status == :active
    assert e.objectives[@employees].def.failure_ms == 210_000
    assert PublicEvent.required(e.objectives[@employees]) == 5
  end

  test "the casts that count: the reprogramming spell on a bot, and nothing else" do
    e = at_the_station()

    {e, _} = PublicEvent.ability_cast(e, @player.guid, @reprogram_spell, [@pricing_bot], 2_000)
    assert e.objectives[@reprogram].count == 1
    assert e.objectives[@employees].count == 0

    {e, _} = PublicEvent.ability_cast(e, @player.guid, @reprogram_spell, [@battlebot], 2_100)
    assert e.objectives[@reprogram].count == 1
    assert e.objectives[@employees].count == 1

    # Another spell on a bot counts nothing.
    {e, _} = PublicEvent.ability_cast(e, @player.guid, 1_817, [@pricing_bot], 2_200)
    assert e.objectives[@reprogram].count == 1
    assert PublicEvent.ability_cast?(e, @reprogram_spell)
  end

  test "the client's spells and units exist, and every one the station needs stands in the mall" do
    assert {:ok,
            %{
              description:
                "WF14 - w3094 - Slashing Prices - Reprogram Pricing Bots - DWS - Tier 1"
            }} =
             BezgelorData.Store.get(:spells, @reprogram_spell)

    assert {:ok, %{description: "WF14 - PE679 W3094 - Slashing Prices - Bot Hazard - Tier 1"}} =
             BezgelorData.Store.get(:spells, @hazard)

    assert SlashingPrices.reprogram_spell() == @reprogram_spell
    assert SlashingPrices.hazard_spell() == @hazard

    placed = MapSet.new(Instances.spawns(Instances.for_world(@mall), :normal), & &1.creature_id)
    d = Definitions.get(@event)

    credited = d.credit |> Map.get(@reprogram, %{}) |> Map.get(:activate, [])

    relied =
      Enum.uniq(
        d.abilities[@reprogram].creatures ++ d.abilities[@employees].creatures ++ credited
      )

    assert @pricing_bot in relied and @battlebot in relied

    for id <- relied do
      assert id in placed,
             "creature #{id} is counted by the Slashing Prices station but the mall places it nowhere"
    end

    # And the zone really spawns them: a station with no bot cannot be finished.
    zone = zone()
    assert eventually(fn -> length(bots(zone, @pricing_bot)) >= 15 end, 20_000)
    assert eventually(fn -> length(bots(zone, @battlebot)) == 5 end, 10_000)
    assert script_errors(zone) == []
  end

  # -- the station in the zone -------------------------------------------------------------

  test "the station opens with the reprogramming spell on the tracker" do
    zone = zone()
    {_conn, _player} = shopper(zone)
    open_the_station(zone)

    # ServerQuestSpellShortcut: 78051, reason 3 (a public event objective), its source the
    # objective's id, added: one for the station's count (4480) and one for the employees' goal
    # beside it (4647). Both come with the same packet burst, so both are read from one wait.
    got =
      await_shortcuts([
        {@reprogram_spell, @reprogram, true},
        {@reprogram_spell, @employees, true}
      ])

    assert got != nil
    assert count(zone, @reprogram) == 0
    assert script_errors(zone) == []
  end

  test "fifteen reprogrammed price bots are the station, and the spell comes off the tracker" do
    zone = zone()
    {_conn, player} = shopper(zone)
    open_the_station(zone)
    await_shortcuts([{@reprogram_spell, @reprogram, true}])

    bots = bots(zone, @pricing_bot)
    assert length(bots) >= 15

    for bot <- Enum.take(bots, 15) do
      reprogram(zone, player, bot.entity.guid)
      _ = zone_state(zone)
    end

    assert eventually(fn -> count(zone, @reprogram) == 15 end, 10_000),
           "the count stands at #{count(zone, @reprogram)}"

    assert eventually(fn -> status(zone, @reprogram) == :succeeded end, 5_000)
    # The spell comes off the tracker as the station ends, and the script settles.
    assert await_shortcuts([
             {@reprogram_spell, @reprogram, false},
             {@reprogram_spell, @employees, false}
           ])

    assert eventually(fn -> script_state(zone, "SlashingPrices")[:done] end, 5_000)
    assert script_errors(zone) == []
  end

  test "a corrupted bot drops prices and zaps the shopper beside it with the client's hazard" do
    zone = zone()
    {conn, player} = shopper(zone)
    open_the_station(zone)

    # Stand beside a pricing bot (its own hazard reaches two metres; the script casts it for the bot).
    bot = hd(bots(zone, @pricing_bot))
    :ok = BezgelorWorld.CreatureViewers.add(bot.entity.guid, conn)
    {x, y, z} = bot.entity.position
    Instance.player_moved(zone, player, {x + 1.0, y, z}, {0.0, 0.0, 0.0})
    _ = zone_state(zone)

    assert SlashingPrices.price_drop_ms() > 0 and SlashingPrices.ruin_drops() > 0

    # The bot's hazard is the client's own Spell4 78060, sent as its cast.
    started = await_spell(@hazard, 20_000)
    assert started, "the corrupted bot never cast its hazard"

    # The drops are counted while the station runs: the script's own score.
    assert eventually(fn -> (script_state(zone, "SlashingPrices") || %{})[:drops] > 0 end, 25_000)
    assert status(zone, @reprogram) == :active
    assert script_errors(zone) == []
  end

  test "out of time: the five-minute goal fails and the station ends as a failure" do
    zone = zone()
    {_conn, _player} = shopper(zone)
    open_the_station(zone)

    assert :ok = expire_the_goal(zone)

    assert eventually(fn -> finished(zone) end, 15_000),
           "the run kept going after the station was lost"

    lost = finished(zone)

    assert lost.status == :failure
    assert %{status: :failed} = Enum.find(lost.objective_states, &(&1.id == @timer))
    assert %{status: :failed} = Enum.find(lost.objective_states, &(&1.id == @reprogram))
    assert eventually(fn -> script_state(zone, "SlashingPrices")[:done] end, 5_000)
    assert script_errors(zone) == []
  end

  test "the station's own lose rule: prices dropped too low end it as a failure" do
    zone = zone()
    {_conn, _player} = shopper(zone)
    open_the_station(zone)

    # One drop short of ruin, as the scripts' own clock would have it after long enough with the
    # bots unreprogrammed: the next drop ruins the profits.
    assert :ok = one_drop_short(zone)

    assert eventually(fn -> finished(zone) end, 30_000),
           "the station never lost on the price drops"

    lost = finished(zone)

    assert lost.status == :failure
    assert %{status: :failed} = Enum.find(lost.objective_states, &(&1.id == @reprogram))
    assert eventually(fn -> script_state(zone, "SlashingPrices")[:done] end, 5_000)
    assert script_errors(zone) == []
  end

  # -- the zone ----------------------------------------------------------------------------

  defp zone do
    start_zone(
      world_id: @mall,
      instance_id: System.unique_integer([:positive]),
      instance: %{kind: :expedition, difficulty: 0, defeated: []},
      scripts: [{:spell, [@reprogram_spell], SlashingPrices, nil}]
    )
  end

  defp running(zone) do
    zone |> activity(:public_events) |> Map.get(:running) |> Enum.find(&(&1.id == @event))
  end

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

  defp bots(zone, creature_id), do: creatures_of(zone, creature_id, @everywhere, 100_000.0)

  defp zone_state({world_id, instance}),
    do: GenServer.call(Instance.via_tuple(world_id, instance), :get_state, 30_000)

  # The station's own step, opened by hand: the run's order (the greeter and the station before this
  # one) is the 679 definition's, played by `mall_run_flow_test`.
  defp open_the_station(zone) do
    assert :ok = activity(zone, {:start, @event, :zone})
    assert eventually(fn -> running(zone) end, 5_000), "the run did not start"
    assert :ok = activity(zone, {:activate, @event, @reprogram})

    assert eventually(fn -> status(zone, @reprogram) == :active end, 5_000),
           "the station did not open"

    assert eventually(fn -> status(zone, @timer) == :active end, 5_000),
           "the five-minute goal did not open"

    assert eventually(fn -> status(zone, @employees) == :active end, 5_000),
           "the employees' goal did not open"
  end

  defp shopper(zone) do
    conn = connection()
    player = enter(zone, conn, position: @shopper_place, id: 7_701, health: 100_000_000)
    {conn, player}
  end

  # One cast of the client's reprogramming spell on a bot, from beside it: the zone credits the
  # station's count when the cast executes (78051 is a 2.5 s cast, so each press waits it out).
  defp reprogram(zone, player, guid) do
    bot =
      (bots(zone, @pricing_bot) ++ bots(zone, @battlebot))
      |> Enum.find(&(&1.entity.guid == guid))

    assert bot, "no bot #{guid}"
    {x, y, z} = bot.entity.position
    Instance.player_moved(zone, player, {x + 1.0, y, z}, {0.0, 0.0, 0.0})
    _ = zone_state(zone)
    before = count(zone, @reprogram) + count(zone, @employees)

    Instance.cast_objective_ability(zone, player, %{
      spell4_id: @reprogram_spell,
      target_id: guid,
      client_cast_id: System.unique_integer([:positive])
    })

    assert eventually(
             fn -> count(zone, @reprogram) + count(zone, @employees) > before end,
             12_000
           ),
           "the reprogramming cast on #{guid} counted nothing"

    _ = zone_state(zone)
    :ok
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

  # Waits until every `{spell, source, add}` has been seen, keeping the shortcuts seen on the way
  # (they come in one burst, so waiting for them one at a time would throw the others away).
  defp await_shortcuts(wanted) do
    deadline = System.monotonic_time(:millisecond) + 10_000
    await_shortcuts(wanted, MapSet.new(), deadline)
  end

  defp await_shortcuts(wanted, seen, deadline) do
    packets = collect_packets(120)

    seen =
      Enum.reduce(shortcuts(packets), seen, fn {spell, reason, source, add}, acc ->
        if {spell, source, add} in wanted and reason == 3,
          do: MapSet.put(acc, {spell, source, add}),
          else: acc
      end)

    cond do
      Enum.all?(wanted, &MapSet.member?(seen, &1)) ->
        seen

      System.monotonic_time(:millisecond) > deadline ->
        flunk("no shortcut of #{inspect(wanted -- MapSet.to_list(seen))} on the tracker")

      true ->
        await_shortcuts(wanted, seen, deadline)
    end
  end

  # A ServerSpellStart of `spell` within `ms` (the client's own cast bar of it).
  defp await_spell(spell, ms) do
    deadline = System.monotonic_time(:millisecond) + ms
    await_spell(spell, deadline)
  end

  defp await_spell(spell, deadline) do
    packets = collect_packets(150)

    cond do
      Enum.any?(packets, fn
        {:server_spell_start, <<_cast::little-32, ^spell::little-32, _::binary>>} -> true
        _ -> false
      end) ->
        true

      System.monotonic_time(:millisecond) > deadline ->
        false

      true ->
        await_spell(spell, deadline)
    end
  end

  # Move the five-minute goal's start back past its own failure time: the zone's next activity tick
  # finds it overdue and fails it.
  defp expire_the_goal({world_id, instance} = zone) do
    :sys.replace_state(Instance.via_tuple(world_id, instance), fn state ->
      events = BezgelorWorld.Zone.PublicEvents.get(state)
      event = events.events[@event]
      o = event.objectives[@timer]

      event = %{
        event
        | objectives:
            Map.put(event.objectives, @timer, %{o | activated_at: o.activated_at - 300_001})
      }

      %{state | public_events: %{events | events: Map.put(events.events, @event, event)}}
    end)

    _ = zone_state(zone)
    :ok
  end

  # The script's price drops one short of ruin: the next tick's drops are the station's loss. The
  # script instance's state is the zone's own (`Zone.Scripts`, `:scripts`), read and written through it.
  defp one_drop_short({world_id, instance} = zone) do
    name = "SlashingPrices"
    %{id: id} = find_script(zone, name) || flunk("no script #{name}")
    key = {:spell, @reprogram_spell, id}

    :sys.replace_state(Instance.via_tuple(world_id, instance), fn state ->
      scripts = state.scripts

      case scripts.instances[key] do
        nil ->
          state

        i ->
          prompt = %{i | state: Map.put(i.state, :drops, SlashingPrices.ruin_drops() - 1)}
          %{state | scripts: %{scripts | instances: Map.put(scripts.instances, key, prompt)}}
      end
    end)

    _ = zone_state(zone)
    :ok
  end

  defp find_script(zone, name), do: Enum.find(script_list(zone), &(&1.name == name))
end
