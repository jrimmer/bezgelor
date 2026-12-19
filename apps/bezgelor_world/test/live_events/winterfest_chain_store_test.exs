defmodule BezgelorWorld.LiveEvents.WinterfestChainStoreTest.Relay do
  @moduledoc false
  # (a test's hand: `trigger(zone, "Relay", :on_signal, [action])` runs that public event action)
  use BezgelorWorld.Script

  @impl true
  def on_signal(:do, action, _ctx), do: [action]
  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.LiveEvents.WinterfestChainStoreTest do
  @moduledoc """
  CHAIN STORE in a real zone instance (`BezgelorWorld.ScriptCase`): the SuperMall's public event
  679, world 3094.

  Retail: a room with swinging chains and patrolling chain bots; the player collects fourteen
  trinkets without being hit. The station's goal is 4479 (14 trinkets), its three-minute goal 4539
  runs beside it, and 4540 ("Don't get hit by a Chain Anchor or a Protostar Chainbot") is its lose
  rule: a catch fails the store's attempt with it.

  The trinkets, the anchors and the bots are the client's units; their places, the sweep's reach and
  period and the rule that a catch fails the store are designed
  (`BezgelorWorld.Scripts.Winterfest.ChainStore`, `docs/design/designed-values.md`, "The Winterfest
  mall stations").
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.PublicEvent.Definitions
  alias BezgelorWorld.WinterfestStations

  @event 679
  @station 4479
  @timer 4539
  @lose_rule 4540
  @mall 3094
  @trinket 68_214
  @anchor 68_245
  @anchor_spell 77_322
  @chainbot_spell 77_324

  defp definition do
    [d] =
      Definitions.parse(%{
        "events" => [
          %{
            "id" => @event,
            "start" => %{"kind" => "script"},
            "anchor" => [434.739, -885.248, 496.667],
            "radius" => 200,
            "sequence" => [[@station]],
            "alongside" => %{"#{@station}" => [@timer, @lose_rule]},
            "succeed_with" => %{"#{@station}" => [@timer, @lose_rule]},
            "may_fail" => [@timer, @lose_rule, @station],
            "not_required" => [@timer, @lose_rule],
            "credit" => %{"#{@station}" => %{"activate" => [@trinket]}}
          }
        ]
      })
      |> Map.values()

    d
  end

  defp zone do
    start_zone(
      world_id: @mall,
      instance_id: 4_502 + System.unique_integer([:positive]),
      public_events: [definition()],
      scripts: [
        {:map, [@mall], BezgelorWorld.Scripts.Winterfest.ChainStore, nil},
        {:map, :all, BezgelorWorld.LiveEvents.WinterfestChainStoreTest.Relay, nil}
      ],
      instance: %{kind: :expedition, difficulty: 0, defeated: []}
    )
  end

  defp objective(zone, id) do
    public_events(zone)
    |> Map.get(@event, %{objective_states: []})
    |> Map.get(:objective_states, [])
    |> Enum.find(&(&1.id == id))
  end

  defp trinkets(zone) do
    {x, y, z} = WinterfestStations.center(:chain_store)
    creatures_of(zone, @trinket, {x, y, z}, 60.0)
  end

  defp at_the_store(zone) do
    {x, y, z} = WinterfestStations.center(:chain_store)
    enter(zone, connection(), position: {x, y, z}, health: 10_000_000)
  end

  defp open(zone) do
    assert :ok = activity(zone, {:start, @event, :gm})

    assert eventually(fn -> match?(%{status: :active}, objective(zone, @station)) end, 4_000),
           "the station did not open: #{inspect(objective(zone, @station))}"

    # The chains and the bots sweep from the moment the store opens.
    assert eventually(fn -> match?(%{status: :active}, objective(zone, @timer)) end, 4_000)
    assert eventually(fn -> match?(%{status: :active}, objective(zone, @lose_rule)) end, 4_000)
  end

  test "the store places fourteen trinkets, its anchors and its bots, all of them client units" do
    zone = zone()
    data = WinterfestStations.station(:chain_store)

    assert length(trinkets(zone)) == 14
    assert data.trinkets == 14
    assert data.chain_anchor == @anchor
    assert @trinket in WinterfestStations.creature_ids(:chain_store)

    {x, y, z} = WinterfestStations.center(:chain_store)
    assert length(creatures_of(zone, @anchor, {x, y, z}, 60.0)) == data.anchors
    assert length(creatures_of(zone, data.chainbot, {x, y, z}, 60.0)) == data.bots

    for id <- WinterfestStations.creature_ids(:chain_store) do
      assert {:ok, _} = BezgelorData.get_creature(id),
             "Creature2 #{id} is not in the client's table"
    end
  end

  test "fourteen trinkets are the store, and its three-minute goal succeeds with it" do
    zone = zone()
    player = at_the_store(zone)
    open(zone)

    for trinket <- trinkets(zone),
        do: Instance.activate_unit(zone, player, trinket.entity.guid, :plain)

    assert eventually(fn -> match?(%{status: :succeeded}, objective(zone, @station)) end, 5_000),
           "the fourteen trinkets did not win the store: #{inspect(objective(zone, @station))}"

    assert eventually(fn -> match?(%{status: :succeeded}, objective(zone, @timer)) end, 3_000),
           "succeed_with: the three-minute goal did not succeed with the store"

    assert script_errors(zone) == []
  end

  test "a chain catches a member standing by an anchor: 4540 fails and the store's attempt ends" do
    zone = zone()
    data = WinterfestStations.station(:chain_store)

    [anchor | _] =
      creatures_of(zone, data.chain_anchor, WinterfestStations.center(:chain_store), 60.0)

    # The player stands on the anchor, so the store's sweep reaches them.
    player = enter(zone, connection(), position: anchor.entity.position, health: 10_000_000)
    open(zone)

    # Two trinkets collected before the catch: the store's attempt is under way.
    [first, second | _] = trinkets(zone)
    Instance.activate_unit(zone, player, first.entity.guid, :plain)
    Instance.activate_unit(zone, player, second.entity.guid, :plain)
    assert eventually(fn -> match?(%{count: 2}, objective(zone, @station)) end, 3_000)

    assert :ok = trigger(zone, "ChainStore", :on_timer, [:chain_sweep, nil])

    assert eventually(fn -> match?(%{status: :failed}, objective(zone, @lose_rule)) end, 5_000),
           "the chain did not catch the player: #{inspect(objective(zone, @lose_rule))}"

    # The caught member carries the client's Chained spell of what caught them.
    await_spell_start(@anchor_spell, 2_000)

    # A catch ends the store's attempt: the goal fails with the lose rule, so the station is over
    # and the run moves on (may_fail on both), and its chains stop.
    assert eventually(fn -> match?(%{status: :failed}, objective(zone, @station)) end, 5_000),
           "the caught store did not end: #{inspect(objective(zone, @station))}"

    assert :ok = trigger(zone, "ChainStore", :on_timer, [:chain_sweep, nil])
    collect_packets_for(500)
    assert %{status: :failed} = objective(zone, @lose_rule)

    # The station's state has no stuck sweep: its own timer is cancelled at the end.
    assert %{caught?: true} = script_state(zone, "ChainStore")
    assert script_errors(zone) == []
  end

  test "a chain bot's catch plays the client's bot spell" do
    zone = zone()
    data = WinterfestStations.station(:chain_store)
    [bot | _] = creatures_of(zone, data.chainbot, WinterfestStations.center(:chain_store), 60.0)

    # The bot patrols, so the member stands where it is now and the store's sweep goes at once.
    _player = enter(zone, connection(), position: bot.entity.position, health: 10_000_000)
    open(zone)
    assert :ok = trigger(zone, "ChainStore", :on_timer, [:chain_sweep, nil])

    assert eventually(fn -> match?(%{status: :failed}, objective(zone, @lose_rule)) end, 5_000),
           "the bot did not catch the player: #{inspect(objective(zone, @lose_rule))}"

    assert eventually(fn -> match?(%{status: :failed}, objective(zone, @station)) end, 5_000)

    # The caught member carries the client's own Chained (Bot Version/Aura) spell, 77324.
    await_spell_start(@chainbot_spell, 2_000)
    assert script_errors(zone) == []
  end

  test "out of time: the three-minute goal fails and the store's own goal is untouched" do
    zone = zone()
    _player = at_the_store(zone)
    open(zone)

    assert :ok = trigger(zone, "Relay", :on_signal, [:do, {:public_event, :fail, @event, @timer}])
    assert eventually(fn -> match?(%{status: :failed}, objective(zone, @timer)) end, 3_000)

    # may_fail: the trinkets can still be collected.
    assert %{status: :active} = objective(zone, @station)
    assert script_errors(zone) == []
  end
end
