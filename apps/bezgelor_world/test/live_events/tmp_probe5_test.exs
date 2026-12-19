defmodule BezgelorWorld.LiveEvents.TmpProbe5Test do
  use BezgelorWorld.ScriptCase, async: false
  @moduletag timeout: 300_000
  alias BezgelorWorld.Zone.{Instance, Creatures, PublicEvents}
  alias BezgelorWorld.Scripts.Winterfest.Deals
  @event 679
  @deal_objective 4476
  @price_bar 80_254
  @freeze 80_259
  @shopper_place {470.0, -908.1, 280.0}

  defp zone do
    start_zone(world_id: 3094, instance_id: System.unique_integer([:positive]),
      instance: %{kind: :expedition, difficulty: 0, defeated: []},
      scripts: [{:spell, [@price_bar], Deals, nil}])
  end
  defp zone_state({w, i}), do: GenServer.call(Instance.via_tuple(w, i), :get_state, 30_000)
  defp running(zone), do: zone |> activity(:public_events) |> Map.get(:running) |> Enum.find(&(&1.id == @event))
  defp objective(zone, id) do
    case running(zone) do
      nil -> nil
      e -> Enum.find(e.objective_states, &(&1.id == id))
    end
  end

  test "last status after timeout" do
    zone = zone()
    conn = connection()
    _ = enter(zone, conn, position: @shopper_place, id: 7_701, health: 100_000_000)
    assert :ok = activity(zone, {:start, @event, :zone})
    assert eventually(fn -> running(zone) end, 5_000)
    assert :ok = activity(zone, {:activate, @event, @deal_objective})
    assert eventually(fn -> (objective(zone, @deal_objective) || %{})[:status] == :active end, 5_000)
    :sys.replace_state(Instance.via_tuple(elem(zone, 0), elem(zone, 1)), fn state ->
      events = PublicEvents.get(state)
      event = events.events[@event]
      o = event.objectives[4543]
      event = %{event | objectives: Map.put(event.objectives, 4543, %{o | activated_at: o.activated_at - 120_001})}
      %{state | public_events: %{events | events: Map.put(events.events, @event, event)}}
    end)
    Process.sleep(2_500)
    st = zone_state(zone)
    IO.inspect(Map.get(PublicEvents.get(st).last, 679), label: "last")
    IO.inspect(script_state(zone, "Deals"), label: "script")
    IO.inspect(zone_state(zone).player_info[BezgelorWorld.ScriptCase.player_guid()].event_abilities, label: "abilities")
  end

  test "reach of a press" do
    zone = zone()
    conn = connection()
    _ = enter(zone, conn, position: @shopper_place, id: 7_701, health: 100_000_000)
    guid = BezgelorWorld.ScriptCase.player_guid()
    assert :ok = activity(zone, {:start, @event, :zone})
    assert eventually(fn -> running(zone) end, 5_000)
    assert :ok = activity(zone, {:activate, @event, @deal_objective})
    assert eventually(fn -> (objective(zone, @deal_objective) || %{})[:status] == :active end, 5_000)
    _ = collect_packets(300)
    mobiles = creatures_of(zone, 68_238, {0.0,0.0,0.0}, 100_000.0)
    m = Enum.min_by(mobiles, &dist(&1.entity.position, @shopper_place), fn -> nil end)
    {x, y, z} = m.entity.position
    near = Enum.filter(mobiles, &(dist(&1.entity.position, {x+1.0,y,z}) <= 10.0))
    IO.inspect(length(near), label: "within 10m")
    Instance.player_moved(zone, guid, {x + 1.0, y, z}, {0.0, 0.0, 0.0})
    _ = zone_state(zone)
    IO.inspect(BezgelorWorld.CreatureViewers.viewers(m.entity.guid) |> length(), label: "viewers after move")
    Process.sleep(200)
    IO.inspect(BezgelorWorld.CreatureViewers.viewers(m.entity.guid) |> length(), label: "viewers after sleep")
    IO.inspect(length(creatures_of(zone, 68_238, {0.0,0.0,0.0}, 100_000.0)), label: "mobiles2")
    Instance.cast_objective_ability(zone, guid, %{spell4_id: @price_bar, target_id: m.entity.guid, client_cast_id: 1})
    Process.sleep(500)
    c = zone_state(zone).player_info[guid].caster
    IO.inspect({map_size(c.pending), Map.keys(c.pending), c.finishing |> map_size()}, label: "caster after 0.5s")
    Process.sleep(3_000)
    c = zone_state(zone).player_info[guid].caster
    IO.inspect({map_size(c.pending), c.cooldowns}, label: "caster after 3.5s")
    packets = collect_packets_for(500)
    IO.inspect(Enum.frequencies(Enum.map(packets, &elem(&1, 0))), label: "ops")
    IO.inspect(objective(zone, @deal_objective), label: "obj")
    st = zone_state(zone)
    frozen = Enum.filter(near, fn n ->
      st.zone_creatures |> Creatures.auras(n.entity.guid) |> Map.values() |> Enum.any?(&(&1.spell4_id == @freeze))
    end)
    IO.inspect(length(frozen), label: "frozen count")
    IO.inspect(BezgelorWorld.CreatureViewers.viewers(m.entity.guid) |> length(), label: "viewers")
    a = st.zone_creatures |> Creatures.auras(m.entity.guid) |> Map.values() |> Enum.find(&(&1.spell4_id == @freeze))
    IO.inspect(a && Map.take(a, [:cc_state, :duration, :expires_at, :effect_unique_id]), label: "aura")
    IO.inspect(Enum.frequencies(Enum.map(packets, &elem(&1, 0))), label: "ops")
    IO.inspect(Enum.filter(packets, &(elem(&1,0) in [:server_entity_cc_state_set, :server_entity_cc_state_remove])) |> Enum.map(fn {op,d} -> {op, binary_part(d, 0, min(byte_size(d), 8))} end), label: "cc")
  end

  defp dist({x1, y1, z1}, {x2, y2, z2}), do: :math.sqrt((x1-x2)*(x1-x2)+(y1-y2)*(y1-y2)+(z1-z2)*(z1-z2))
end
