defmodule BezgelorWorld.Shiphand.RageLogicTest do
  @moduledoc """
  Rage Logic in a real zone instance (ScriptCase), every packet checked by the client oracle when it is available: the vehicle
  choice on the Positron (event 213) takes the group down to the asteroid and begins event 214; the Ragebots and the thrusters, the
  Overseerbots, the factory, the signal relay, the teleporter (the group is taken to the corridor before Axiom's control room) and
  Axiom. The thrusters and the factory's machines are used by the player, as in the game, not advanced.
  """
  use BezgelorWorld.ScriptCase, async: false
  import BezgelorWorld.ShiphandHelpers

  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Scripts.{RageLogic, RageLogicAsteroid, RageLogicHack}
  alias BezgelorWorld.Zone.Instance

  @lobby 213
  @event 214

  defp zone,
    do:
      start_zone(
        scripts: [
          {:map, :all, RageLogic, nil},
          {:map, :all, RageLogicAsteroid, nil},
          {:public_event, [@event], RageLogic.Event, nil},
          {:spell, [43_616], RageLogicHack, nil}
        ]
      )

  # On the asteroid, event 214 running.
  defp landed do
    zone = zone()
    player = enter_sturdy(zone, connection(), position: wl(24_958), id: 7_701)
    flush()
    assert eventually(fn -> event(zone, @lobby) end, 3_000)
    advance(zone, @lobby, 781)
    assert eventually(fn -> match?(%{status: :active}, event(zone, @event)) end, 10_000)
    {zone, player}
  end

  defp all(zone, id), do: creatures_of(zone, id, {0.0, 0.0, 0.0}, 100_000.0)
  defp living(zone, id), do: zone |> all(id) |> Enum.reject(&(&1.ai.state == :dead))
  defp kill(zone, guid), do: damage(zone, guid, player_guid(), 100_000_000)
  defp health(zone, guid), do: Instance.get_creature(zone, guid).entity.health

  defp hack(zone, player, %{entity: %{guid: guid, position: at}}, cast) do
    move(zone, player, at)
    Instance.cast_objective_ability(zone, player, %{spell4_id: 43_616, target_id: guid, client_cast_id: cast, confirm_cast: true})
  end

  # The player walks to each unit of the ids and uses it: every one counts once, and has an entry of the checklist of its own.
  defp use_each(zone, player, creature_ids, objective) do
    assert eventually(fn -> Enum.all?(creature_ids, &(count_of(zone, &1) > 0)) end, 10_000)
    units = Enum.flat_map(creature_ids, &creatures_of(zone, &1, {0.0, 0.0, 0.0}, 100_000.0))
    entries = Enum.map(units, & &1.spawn_def.quest_checklist_idx)
    assert Enum.sort(entries) == Enum.to_list(0..(length(units) - 1))

    for {unit, n} <- Enum.with_index(units, 1) do
      {x, y, z} = unit.entity.position
      # (the thrusters' spell has a cooldown of a second)
      Process.sleep(1_200)
      move(zone, player, {x + 3.0, y, z})
      Instance.activate_unit(zone, player, unit.entity.guid, :cast, n)

      counted? = fn ->
        answer_interactions(zone, player)
        match?(%{count: ^n}, objective(zone, @event, objective)) or match?(%{status: :succeeded}, objective(zone, @event, objective))
      end

      assert eventually(counted?, 10_000),
             "unit #{n} (#{unit.entity.creature_id}) did not count: #{inspect(objective(zone, @event, objective))}"
    end
  end

  # The machines' spells open the client's interaction window: the player finishes it, as the client answers.
  defp answer_interactions(zone, player) do
    receive do
      {:sent, :server_spell_start, <<cast_id::little-32, _::binary>>, _} ->
        Instance.client_side_interaction(zone, player, cast_id, 3)
        Instance.client_side_interaction(zone, player, cast_id, 1)
        answer_interactions(zone, player)
    after
      0 -> :ok
    end
  end

  test "the vehicle choice begins the assault; the assault ends with Axiom; gold with every optional objective" do
    zone = zone()
    player = enter_sturdy(zone, connection(), position: wl(24_958), id: 7_701)
    flush()

    # The Positron: event 213, one objective.
    assert eventually(fn -> event(zone, @lobby) end, 3_000)
    assert %{status: :active} = objective(zone, @lobby, 781)
    assert event(zone, @event) == nil
    advance(zone, @lobby, 781)
    assert eventually(fn -> match?(%{status: :active}, event(zone, @event)) end, 10_000)
    down = await_teleport()
    assert_in_delta elem(down.position, 0), elem(wl(24_756), 0), 1.0

    # The asteroid: the Ragebots, the thrusters and the scanners from the start of event 214; the Overseerbots and the
    # Drillers are not on the tracker yet, and the infected Freebots' objective never is.
    for id <- [783, 784, 1493, 4704], do: assert(%{status: :active} = objective(zone, @event, id))
    for id <- [786, 787, 788, 789, 1496, 1499], do: assert(%{status: :inactive} = objective(zone, @event, id))
    assert eventually(fn -> count_of(zone, 43_827) == 6 and count_of(zone, 32_365) == 3 end, 10_000)

    # A kill is credit like any other (a Ragebot Swarmer is on the surface).
    swarmer = hd(creatures_of(zone, 32_302, {0.0, 0.0, 0.0}, 100_000.0))
    damage(zone, swarmer.entity.guid, player_guid(), 100_000_000)
    assert eventually(fn -> match?(%{count: 1}, objective(zone, @event, 783)) end, 10_000)

    kill_all(zone, [43_827])
    await_status(zone, @event, 1493, :succeeded)

    # The Overseerbots come when the Ragebots are done.
    assert count_of(zone, 44_232) == 0
    advance(zone, @event, 783, 50)
    await_status(zone, @event, 783, :succeeded)
    await_status(zone, @event, 1499, :active)
    assert eventually(fn -> count_of(zone, 44_232) == 3 end, 10_000)
    kill_all(zone, [44_232])
    await_status(zone, @event, 1499, :succeeded)

    # The three thrusters open the factory's door (phase 2 comes in when 786 opens).
    use_each(zone, player, [32_365], 784)
    await_status(zone, @event, 784, :succeeded)
    await_status(zone, @event, 786, :active)
    assert eventually(fn -> count_of(zone, 32_420) == 1 and count_of(zone, 44_528) == 2 and count_of(zone, 43_273) > 0 end, 10_000)
    move(zone, player, wl(36_417))
    await_status(zone, @event, 786, :succeeded)

    # The factory: six machines, twenty defenders; the Drillers hacked for the medal.
    for id <- [787, 789, 1496], do: await_status(zone, @event, id, :active)
    use_each(zone, player, [44_528, 32_422, 32_423], 787)
    await_status(zone, @event, 787, :succeeded)
    advance(zone, @event, 789, 20)
    await_status(zone, @event, 789, :succeeded)
    advance(zone, @event, 1496, 3)
    assert %{status: :inactive} = objective(zone, @event, 788)

    # The signal relay, the teleporter: the group is taken to Axiom's control room (phase 3).
    advance(zone, @event, 1529)
    await_status(zone, @event, 790, :active)
    move(zone, player, wl(24_994))
    await_status(zone, @event, 790, :succeeded)
    up = await_teleport()
    assert_in_delta elem(up.position, 0), elem(wl(24_962), 0), 1.0
    assert eventually(fn -> count_of(zone, 32_326) == 1 end, 10_000)
    move(zone, player, wl(51_033))
    await_status(zone, @event, 5107, :succeeded)

    # Axiom.
    await_status(zone, @event, 791, :active)
    kill_all(zone, [32_326])
    assert eventually(fn -> match?(%{status: :success}, event(zone, @event)) end, 10_000)
    assert event(zone, @event).medals == %{7_701 => 3}
    assert_action(zone, {:match, :finish, :success})
    assert_packets_accepted()
  end

  test "the three thrusters alone open the way into the factory; the Ragebots stay a goal" do
    {zone, player} = landed()
    use_each(zone, player, [32_365], 784)
    await_status(zone, @event, 786, :active)
    assert %{status: :active} = objective(zone, @event, 783)
    assert %{status: :inactive} = objective(zone, @event, 1499)
  end

  test "ending the vehicle choice does not end the match" do
    {zone, _player} = landed()
    refute Enum.any?(actions(zone), &match?({:match, :finish, _}, &1))
  end

  test "the Overseerbots count when all three fall within the minute; else the fallen ones are back and the count is 0" do
    {zone, _player} = landed()
    advance(zone, @event, 783, 50)
    await_status(zone, @event, 1499, :active)
    assert eventually(fn -> length(living(zone, 44_232)) == 3 end, 10_000)
    places = fn -> zone |> living(44_232) |> Enum.map(& &1.entity.position) |> Enum.map(fn {x, _, z} -> {round(x), round(z)} end) |> Enum.sort() end
    before = places.()

    # Two of three, and the minute is over.
    for c <- Enum.take(living(zone, 44_232), 2), do: kill(zone, c.entity.guid)
    assert eventually(fn -> match?(%{count: 2}, objective(zone, @event, 1499)) end, 5_000)
    assert_action(zone, {:timer, :overseers, 60_000})
    trigger(zone, "RageLogicAsteroid", :on_timer, [:overseers, nil])
    assert eventually(fn -> length(living(zone, 44_232)) == 3 end, 5_000)
    assert %{status: :active, count: 0} = objective(zone, @event, 1499)
    assert places.() == before
    assert Enum.count(living(zone, 44_232), &match?(%{script_flags: %{no_loot: true}}, &1)) == 2

    # All three.
    for c <- living(zone, 44_232), do: kill(zone, c.entity.guid)
    await_status(zone, @event, 1499, :succeeded)
    # A minute that ends afterwards brings none back.
    trigger(zone, "RageLogicAsteroid", :on_timer, [:overseers, nil])
    Process.sleep(300)
    assert living(zone, 44_232) == []
  end

  test "a hacked Driller fights the Ragebots; one helps at a time, and each counts once" do
    {zone, player} = landed()
    advance(zone, @event, 784, 3)
    await_status(zone, @event, 786, :active)
    move(zone, player, wl(36_417))
    flush()
    await_status(zone, @event, 1496, :active)

    # The button beside 1496 (ServerQuestSpellShortcut, reason 3 = a public event objective, source = its id).
    shortcut = PacketReader.new(await_packet(:server_quest_spell_shortcut))
    assert {:ok, 43_616, shortcut} = PacketReader.read_bits(shortcut, 18)
    assert {:ok, 3, shortcut} = PacketReader.read_bits(shortcut, 3)
    assert {:ok, 1496, _} = PacketReader.read_uint32(shortcut)

    assert eventually(fn -> length(living(zone, 32_325)) > 3 end, 10_000)
    ragebots = fn -> Enum.flat_map([43_273, 43_276, 43_284], &living(zone, &1)) end
    near = fn c -> ragebots.() |> Enum.map(&BezgelorWorld.Script.Context.distance(&1.entity.position, c.entity.position)) |> Enum.min() end
    [first, second | _] = zone |> living(32_325) |> Enum.sort_by(near)
    guid = first.entity.guid
    hurt = fn -> Enum.count(ragebots.(), &(&1.entity.health < &1.entity.max_health)) end
    alive = length(ragebots.())
    assert hurt.() == 0

    hack(zone, player, first, 1)
    assert eventually(fn -> match?(%{count: 1}, objective(zone, @event, 1496)) end, 6_000)
    player_faction = zone |> Instance.get_entity(player) |> elem(1) |> Map.get(:faction)
    assert Instance.get_creature(zone, guid).entity.faction in [player_faction, 166, 167]

    # It drills a Ragebot (the player strikes nobody here) and takes its blows.
    assert eventually(fn -> hurt.() > 0 or length(ragebots.()) < alive end, 15_000)
    assert eventually(fn -> health(zone, guid) < first.entity.max_health end, 5_000)

    # A second one is not turned while the first helps, and the first does not count twice.
    trigger(zone, "RageLogicAsteroid", :on_signal, [:hack, %{player: player, unit: second.entity.guid}])
    trigger(zone, "RageLogicAsteroid", :on_signal, [:hack, %{player: player, unit: guid}])
    Process.sleep(200)
    assert %{count: 1} = objective(zone, @event, 1496)
    assert Instance.get_creature(zone, second.entity.guid).entity.faction == second.entity.faction

    # The first is destroyed: the next can be hacked.
    kill(zone, guid)
    assert eventually(fn -> Enum.all?(living(zone, 32_325), &(&1.entity.guid != guid)) end, 3_000)
    trigger(zone, "RageLogicAsteroid", :on_signal, [:hack, %{player: player, unit: second.entity.guid}])
    assert eventually(fn -> match?(%{count: 2}, objective(zone, @event, 1496)) end, 3_000)
    assert script_errors(zone) == []
    assert_packets_accepted()
  end
end
