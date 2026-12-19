defmodule BezgelorWorld.LiveEvents.TmpProbeDealsTest do
  use BezgelorWorld.ScriptCase, async: false
  @moduletag timeout: 300_000

  alias BezgelorWorld.Zone.Instance
  alias BezgelorWorld.Scripts.Winterfest.Deals

  @event 679
  @mall 3094
  @deal_objective 4476
  @timer_objective 4543
  @price_bar 80_254
  @freeze 80_259
  @player_id 7_701
  @shopper_place {470.0, -908.1, 280.0}

  defp zone do
    start_zone(
      world_id: @mall,
      instance_id: System.unique_integer([:positive]),
      instance: %{kind: :expedition, difficulty: 0, defeated: []},
      scripts: [{:spell, [@price_bar], Deals, nil}]
    )
  end

  defp zone_state({w, i}), do: GenServer.call(Instance.via_tuple(w, i), :get_state, 30_000)
  defp running(zone) do
    zone |> activity(:public_events) |> Map.get(:running) |> Enum.find(&(&1.id == @event))
  end
  defp objective(zone, id) do
    case running(zone) do
      nil -> nil
      e -> Enum.find(e.objective_states, &(&1.id == id))
    end
  end
  defp frozen?(zone, guid) do
    zone |> zone_state() |> Map.fetch!(:zone_creatures) |> BezgelorWorld.Zone.Creatures.auras(guid) |> Map.values() |> Enum.any?(&(&1.spell4_id == @freeze))
  end

  test "probe" do
    zone = zone()
    pid = 7701
    conn = connection()
    _p = enter(zone, conn, position: @shopper_place, id: pid, health: 100_000_000)
    guid = BezgelorWorld.ScriptCase.player_guid(pid)
    assert :ok = activity(zone, {:start, @event, :zone})
    assert eventually(fn -> running(zone) end, 5_000)
    assert :ok = activity(zone, {:activate, @event, @deal_objective})
    assert eventually(fn -> (objective(zone, @deal_objective) || %{})[:status] == :active end, 5_000)
    assert eventually(fn -> (objective(zone, @timer_objective) || %{})[:status] == :active end, 5_000)

    mobiles = creatures_of(zone, 68_238, {0.0, 0.0, 0.0}, 100_000.0)
    IO.inspect(length(mobiles), label: "mobiles")
    m = Enum.min_by(mobiles, &distance(&1.entity.position, @shopper_place), fn -> nil end)
    {x, y, z} = m.entity.position
    print_obj(zone, "before cast")
    Instance.player_moved(zone, guid, {x + 1.0, y, z}, {0.0, 0.0, 0.0})
    _ = zone_state(zone)
    print_obj(zone, "after move")
    Instance.cast_objective_ability(zone, guid, %{spell4_id: @price_bar, target_id: m.entity.guid, client_cast_id: 1})
    for i <- 1..12 do
      Process.sleep(100)
      print_obj(zone, "cast1 #{i}00ms")
    end
    IO.inspect(frozen?(zone, m.entity.guid), label: "frozen after 1")
    info = zone_state(zone).player_info[guid]
    IO.inspect(info.caster.cooldowns, label: "cooldowns")
    IO.inspect(info |> Map.get(:event_abilities), label: "event abilities")
    IO.inspect(objective(zone, @deal_objective), label: "obj")

    m2 = Enum.filter(mobiles, &(&1.entity.guid != m.entity.guid)) |> Enum.min_by(&distance(&1.entity.position, @shopper_place), fn -> nil end)
    {x2, y2, z2} = m2.entity.position
    Instance.player_moved(zone, guid, {x2 + 1.0, y2, z2}, {0.0, 0.0, 0.0})
    _ = zone_state(zone)
    now = System.monotonic_time(:millisecond)
    info = zone_state(zone).player_info[guid]
    IO.inspect({:cd, (info.caster.cooldowns[@price_bar] || 0) - now, :pending, Map.keys(info.caster.pending)}, label: "state before 2")
    Process.sleep(5_200)
    Instance.cast_objective_ability(zone, guid, %{spell4_id: @price_bar, target_id: m2.entity.guid, client_cast_id: 2})
    Process.sleep(1_500)
    IO.inspect(frozen?(zone, m2.entity.guid), label: "frozen after 2")
    IO.inspect(objective(zone, @deal_objective), label: "obj after 2")
    IO.inspect(script_errors(zone), label: "errors")

    # timeout path
    st = zone_state(zone)
    events = BezgelorWorld.Zone.PublicEvents.get(st)
    IO.inspect(Map.keys(events.events), label: "event keys")
    IO.inspect(activity(zone, :public_events) |> get_in([:running, Access.at(0), :objective_states]) |> Enum.filter(&(&1.id in [4476, 4543])), label: "activity keys")
    ev = events.events[@event]
    IO.inspect(Map.keys(ev.objectives), label: "objective keys")
    o = ev.objectives[@timer_objective]
    IO.inspect(o.activated_at, label: "activated_at")
    IO.inspect(o.status, label: "timer status")
    :sys.replace_state(Instance.via_tuple(elem(zone, 0), elem(zone, 1)), fn state ->
      events = BezgelorWorld.Zone.PublicEvents.get(state)
      event = events.events[@event]
      o = event.objectives[@timer_objective]
      event = %{event | objectives: Map.put(event.objectives, @timer_objective, %{o | activated_at: o.activated_at - 120_001})}
      IO.puts("replaced")
      %{state | public_events: %{events | events: Map.put(events.events, @event, event)}}
    end)
    for i <- 1..8 do
      Process.sleep(500)
      IO.inspect({i, (objective(zone, @timer_objective) || %{})[:status], (objective(zone, @deal_objective) || %{})[:status]}, label: "tick")
    end
    IO.inspect(script_state(zone, "Deals"), label: "script state")
    IO.inspect(script_list(zone) |> Enum.map(& &1.name), label: "scripts")
  end

  defp print_obj(zone, label) do
    IO.inspect({label, for(o <- (activity(zone, :public_events) |> get_in([:running, Access.at(0), :objective_states]) || []), o.id in [4476, 4543, 4574], do: {o.id, o.status, o.count})}, label: "obj")
  end

  defp distance({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2) + (z1 - z2) * (z1 - z2))
end
