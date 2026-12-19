defmodule BezgelorWorld.LiveEvents.WinterfestDealsStationTest do
  @moduledoc """
  The Deals station of the SuperMall (world 3094, public event 679) in a real zone instance: the
  station opens with the PrICE Bar (Spell4 80254) on the member's tracker, the Deal Mobiles
  (Creature2 68238) flee from whoever comes near, the bar's freeze (80259) is put on the mobile it
  reaches, each frozen mobile activated counts one deal, fifteen of them are the station within its
  two minutes, and the bar comes back off the tracker when the station ends. Out of time the
  two-minute goal (4543) fails, the station ends as a failure, and nothing is left ticking.

  The mall's instance document places the station's mobiles; the behaviour is
  `BezgelorWorld.Scripts.WinterfestDeals`, designed from the client's rows
  (`docs/design/designed-values.md`): the client names the mobile, the bar, its freeze and the count,
  not how a mobile moves nor how far it runs.
  """
  use BezgelorWorld.ScriptCase, async: false

  @moduletag timeout: 180_000

  alias BezgelorData.Instances
  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.PublicEvent.Definitions
  alias BezgelorWorld.Scripts.WinterfestDeals
  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Zone.{Creatures, Instance}

  @mall 3094
  @event 679
  @deals 4476
  @timer 4543
  @mobile 68_238
  @price_bar 80_254
  @freeze 80_259
  @deal_activation 77_813

  # The Deals store's own area (WorldLocation2 49066) and a shopper's place in it.
  @shopper_place {470.0, -908.1, 280.0}
  @everywhere {0.0, 0.0, 0.0}

  defp zone do
    start_zone(
      world_id: @mall,
      instance_id: System.unique_integer([:positive]),
      instance: %{kind: :expedition, difficulty: 0, defeated: []},
      scripts: [{:map, [@mall], WinterfestDeals, nil}]
    )
  end

  defp running(zone) do
    zone |> activity(:public_events) |> Map.get(:running) |> Enum.find(&(&1.id == @event))
  end

  defp objective(zone, id) do
    case running(zone) do
      nil -> nil
      e -> Enum.find(e.objective_states, &(&1.id == id))
    end
  end

  defp status(zone, id), do: objective(zone, id) && objective(zone, id).status
  defp count(zone, id), do: objective(zone, id) && objective(zone, id).count

  defp mobiles(zone), do: creatures_of(zone, @mobile, @everywhere, 100_000.0)

  # The zone's state (a GenServer call: it also waits for the casts and activations before it).
  defp zone_state({world_id, instance}),
    do: GenServer.call(Instance.via_tuple(world_id, instance), :get_state, 30_000)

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
    assert :ok = activity(zone, {:activate, @event, @deals})
    assert eventually(fn -> status(zone, @deals) == :active end, 5_000), "the station did not open"
    assert eventually(fn -> status(zone, @timer) == :active end, 5_000), "the goal did not open"
  end

  defp shopper(zone) do
    conn = connection()
    player = enter(zone, conn, position: @shopper_place, id: 7_701, health: 100_000_000)
    {conn, player}
  end

  # One deal: the PrICE Bar is cast at a mobile. Its own row proxies the freeze (80259) onto what it
  # reached, so the mobile carries the freeze, and the definition credits the cast on the mobile.
  defp freeze_and_grab(zone, player) do
    # (creatures_of/4 answers the creatures' full state: a unit with health stands)
    mobile = Enum.find(mobiles(zone), &(&1.entity.health > 0 and not frozen?(zone, &1.entity.guid)))
    assert mobile, "no mobile left to freeze"
    guid = mobile.entity.guid

    Instance.cast_objective_ability(zone, player, %{
      spell4_id: @price_bar,
      target_id: guid,
      client_cast_id: System.unique_integer([:positive])
    })

    assert eventually(fn -> frozen?(zone, guid) end, 5_000),
           "the bar's freeze never landed on mobile #{guid}"

    guid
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
      Enum.any?(shortcuts(packets), &match?({^spell, 3, @deals, ^add}, &1)) ->
        true

      System.monotonic_time(:millisecond) > deadline ->
        flunk("no shortcut of #{spell} (add: #{add}) on the tracker")

      true ->
        await_shortcut(spell, add, deadline)
    end
  end

  test "every unit the station counts or credits stands in the mall" do
    placed = MapSet.new(Instances.spawns(Instances.for_world(@mall), :normal), & &1.creature_id)
    definition = Definitions.get(@event)

    relied = Enum.uniq(definition.credit[@deals].activate ++ definition.abilities[@deals].creatures)
    assert relied == [@mobile]

    for id <- relied do
      assert id in placed,
             "creature #{id} is counted by the Deals station but the mall places it nowhere"
    end

    # And the zone really spawns them: a station with no mobile cannot be finished.
    zone = zone()
    assert eventually(fn -> length(mobiles(zone)) >= 15 end, 20_000), "fewer than 15 Deal Mobiles stand"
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
    assert Enum.any?(BezgelorData.Store.get_spell4_effects(@price_bar), &(Map.get(&1, :dataBits00) == @freeze))
  end

  test "the station opens with the PrICE Bar on the member's tracker" do
    zone = zone()
    {_conn, _player} = shopper(zone)
    open_the_station(zone)

    # ServerQuestSpellShortcut: the bar, reason 3 (a public event objective), source 4476, added.
    assert await_shortcut(@price_bar, true)
    assert count(zone, @deals) == 0
    assert status(zone, @deals) == :active
    assert status(zone, @timer) == :active
    assert script_errors(zone) == []
  end

  test "the mobiles flee from a member until the bar freezes them, and fifteen deals are the station" do
    zone = zone()
    {_conn, player} = shopper(zone)
    open_the_station(zone)
    assert await_shortcut(@price_bar, true)

    # A mobile the bar froze counts a deal.
    mobile = freeze_and_grab(zone, player)

    assert eventually(fn -> count(zone, @deals) == 1 end, 5_000),
           "the frozen mobile counted nothing: #{inspect(objective(zone, @deals))}"

    assert frozen?(zone, mobile)

    for _ <- 2..15 do
      freeze_and_grab(zone, player)
      _ = zone_state(zone)
    end

    assert eventually(fn -> count(zone, @deals) == 15 end, 10_000), "the count stands at #{count(zone, @deals)}"
    assert eventually(fn -> status(zone, @deals) == :succeeded end, 5_000)
    # In time: the goal is done with the count rather than run out.
    assert eventually(fn -> status(zone, @timer) == :succeeded end, 5_000)

    # The bar comes off the tracker as the station ends; the script settles.
    assert await_shortcut(@price_bar, false)
    assert eventually(fn -> script_state(zone, "WinterfestDeals")[:done] end, 5_000)
    assert script_errors(zone) == []
  end

  test "out of time: the goal fails, nothing counts and the bar comes off the tracker" do
    zone = zone()
    {_conn, _player} = shopper(zone)
    open_the_station(zone)
    assert await_shortcut(@price_bar, true)

    # The two minutes run out on the event's own clock: the zone ticks the event once a second and
    # PublicEvent.tick fails a goal at its failure time (the Deals definition's test checks the rule
    # itself; this one checks that the station settles when it happens).
    assert eventually(fn -> status(zone, @timer) == :failed end, 130_000), "the goal did not run out"
    assert status(zone, @deals) == :active

    assert await_shortcut(@price_bar, false)
    assert eventually(fn -> script_state(zone, "WinterfestDeals")[:done] end, 5_000)
    assert script_errors(zone) == []
  end
end
