defmodule BezgelorWorld.Shiphand.RageLogicVentsTest.Boss do
  @moduledoc false
  use BezgelorWorld.Script

  @impl true
  def on_signal(:boss, _data, _ctx),
    do: [{:spawn, 32_326, {0.0, 0.0, 0.0}, %{level: 28, faction: 691}}]

  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Shiphand.RageLogicVentsTest do
  @moduledoc """
  Rage Logic (world 1627): the fire out of the factory's pipes (`Scripts.RageLogicVents`), the teleporter on the map's own prop,
  what Axiom's attacks deal, and the Escape Pods of his control room as the way out.
  """
  use BezgelorWorld.ScriptCase, async: false
  import BezgelorWorld.ShiphandHelpers

  alias BezgelorProtocol.Packets.World.ServerEntityCreate
  alias BezgelorWorld.Script.{Encounter, Registry}
  alias BezgelorWorld.Scripts.{RageLogic, RageLogicExit, RageLogicSpeeders, RageLogicVents}
  alias BezgelorWorld.Zone.Instance

  @event 214
  @valve 44_172
  @lid 22_494
  @layout 1_346_535
  @pod 44_977
  @scripts [
    {:map, :all, RageLogic, nil},
    {:map, :all, RageLogicSpeeders, nil},
    {:map, :all, RageLogicVents, nil},
    {:public_event, [@event], RageLogic.Event, nil},
    {:spell, [35_940], RageLogicExit, nil}
  ]

  defp zone(more \\ []), do: start_zone(scripts: @scripts ++ more)
  defp all(zone, id), do: creatures_of(zone, id, {0.0, 0.0, 0.0}, 100_000.0)

  defp health(zone, guid) do
    {:ok, e} = Instance.get_entity(zone, guid)
    e.health
  end

  defp open?(lid), do: {12, 2, 4} in ServerEntityCreate.from_creature(lid).stats
  defp now, do: System.monotonic_time(:millisecond)

  # Looks every 20 ms; the moment it held.
  defp await(holds?, timeout, since \\ now()) do
    cond do
      holds?.() -> now()
      now() - since > timeout -> flunk("did not happen within #{timeout} ms")
      true -> Process.sleep(20) && await(holds?, timeout, since)
    end
  end

  test "a pipe's vent opens every 12.5 s and burns whoever stands before it, then shuts" do
    zone = zone()
    assert eventually(fn -> count_of(zone, @valve) == 3 end, 3_000)
    lids = zone |> all(@lid) |> Enum.filter(&(&1.entity.display_info == 24_987))

    assert Enum.sort(Enum.map(lids, &ServerEntityCreate.from_creature(&1).active_prop_id)) ==
             for(prop <- [600, 602, 605], do: prop * 4_294_967_296 + @layout)

    refute Enum.any?(lids, &open?/1)

    # One player 6 m down the flames' way, the other as far from the pipe, beside it.
    valve = Enum.find(all(zone, @valve), &(elem(&1.entity.position, 0) > 90.0))
    {x, y, z} = valve.entity.position
    yaw = elem(valve.entity.rotation, 0)

    {ahead, beside} =
      {{x - 6 * :math.sin(yaw), y, z - 6 * :math.cos(yaw)},
       {x + 6 * :math.cos(yaw), y, z - 6 * :math.sin(yaw)}}

    burnt = enter_sturdy(zone, connection(), position: ahead, id: 7_711)
    spared = enter_sturdy(zone, connection(), position: beside, id: 7_712)
    {:ok, %{max_health: max}} = Instance.get_entity(zone, burnt)
    {full, spared_full} = {health(zone, burnt), health(zone, spared)}

    lid = fn -> zone |> all(@lid) |> Enum.find(&(&1.entity.guid == hd(lids).entity.guid)) end
    opened = await(fn -> open?(lid.()) end, 14_000)
    assert health(zone, burnt) == full
    await(fn -> health(zone, burnt) < full end, 1_000)
    # (half the maximum health, before the armour)
    assert full - health(zone, burnt) > max * 0.2
    # Away from the fire: it burns on for the others.
    move(zone, burnt, {x + 200.0, y, z})

    assert_in_delta await(fn -> not open?(lid.()) end, 8_000) - opened, 6_000, 300
    assert health(zone, spared) == spared_full

    # And again.
    assert_in_delta await(fn -> open?(lid.()) end, 8_000) - opened, 12_500, 300
    assert script_errors(zone) == []
    assert_packets_accepted()
  end

  test "the way out: once Axiom's event is over an Escape Pod takes the player who uses it out, and only that one" do
    zone = zone()
    player = enter_sturdy(zone, connection(), position: wl(24_962), id: 7_713)
    other = enter_sturdy(zone, connection(), position: wl(24_962), id: 7_714)
    assert eventually(fn -> event(zone, 213) end, 3_000)
    advance(zone, 213, 781)
    assert eventually(fn -> match?(%{status: :active}, event(zone, @event)) end, 10_000)
    assert count_of(zone, @pod) == 0

    assert :ok = activity(zone, {:stop, @event, :success})
    assert eventually(fn -> count_of(zone, @pod) == 2 end, 5_000)
    pods = Enum.sort_by(all(zone, @pod), &(-elem(&1.entity.position, 0)))

    assert Enum.map(pods, &ServerEntityCreate.from_creature(&1).active_prop_id) ==
             for(prop <- [6861, 6862], do: prop * 4_294_967_296 + 1_343_232)

    pod = hd(pods)
    {x, y, z} = pod.entity.position
    move(zone, player, {x - 2.0, y, z})
    flush()
    Instance.activate_unit(zone, player, pod.entity.guid, :cast, 1)
    # (the client asks whether to leave)
    assert_receive {:sent, :server_spell_start, <<cast_id::little-32, _::binary>>, _}, 2_000
    refute Enum.any?(actions(zone), &match?({_, {:leave_instance, _}}, &1))
    Instance.client_side_interaction(zone, player, cast_id, 3)
    Instance.client_side_interaction(zone, player, cast_id, 1)
    assert_action(zone, {:leave_instance, ^player})
    refute Enum.any?(actions(zone), &match?({_, {:leave_instance, ^other}}, &1))
    assert_packets_accepted()
  end

  test "Axiom deals the retail formula's damage: his attacks, measured on a player without armour" do
    spec =
      Registry.lookup(:creature, 32_326)
      |> Enum.find_value(fn {_m, s} -> if is_map(s) and Map.has_key?(s, :abilities), do: s end)

    assert spec.tuning["normal"].damage_scale == 1.0

    hits =
      for ability <- [nil, "Exterminate", "Missile Swarm", "Liquefy"],
          do: {ability || "auto attack", measure(spec, ability)}

    IO.puts(for {name, amounts} <- hits, do: "\nAxiom, #{name}: #{inspect(amounts)}")

    for {name, amounts} <- hits,
        do: assert(Enum.max(amounts, fn -> 0 end) > 300, "#{name}: #{inspect(amounts)}")
  end

  # What one attack of Axiom takes off a player at his feet, each drop of the health on its own (read every 10 ms for 9 s).
  defp measure(spec, name) do
    abilities =
      for a <- spec.abilities,
          a.name == name,
          do: %{a | index: 0, first_ms: 500, every_ms: 20_000, jitter_ms: 0, phases: nil}

    spec = %{spec | abilities: abilities, auto_attack: name == nil, stationary: true}

    zone =
      start_zone(
        scripts: [{:map, :all, __MODULE__.Boss, nil}, {:creature, [32_326], Encounter, spec}]
      )

    player =
      enter(zone, connection(),
        position: {2.0, 0.0, 0.0},
        health: 10_000_000,
        luck: false,
        character: [level: 28]
      )

    :ok =
      Instance.update_entity(zone, player, &%{&1 | health: 10_000_000, max_health: 10_000_000})

    Instance.scripts(zone, {:signal_maps, :boss, nil})

    assert eventually(fn -> count_of(zone, 32_326) == 1 end, 3_000),
           inspect(script_errors(zone), limit: 20)

    boss = hd(all(zone, 32_326))
    {:ok, :damaged, _} = damage(zone, boss.entity.guid, player, 1)
    drops(zone, player, health(zone, player), now() + 9_000, [])
  end

  defp drops(zone, player, last, until, acc) do
    Process.sleep(10)
    current = health(zone, player)
    acc = if current < last, do: [last - current | acc], else: acc
    if now() < until, do: drops(zone, player, current, until, acc), else: Enum.reverse(acc)
  end
end
