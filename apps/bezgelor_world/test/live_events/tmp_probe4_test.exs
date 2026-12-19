defmodule BezgelorWorld.LiveEvents.TmpProbe4Test do
  use BezgelorWorld.ScriptCase, async: false
  @moduletag timeout: 300_000
  alias BezgelorWorld.Zone.Instance
  alias BezgelorWorld.Scripts.Winterfest.Deals
  @event 679
  @deal_objective 4476
  @price_bar 80_254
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

  test "cc packets" do
    zone = zone()
    conn = connection()
    _ = enter(zone, conn, position: @shopper_place, id: 7_701, health: 100_000_000)
    guid = BezgelorWorld.ScriptCase.player_guid()
    assert :ok = activity(zone, {:start, @event, :zone})
    assert eventually(fn -> running(zone) end, 5_000)
    assert :ok = activity(zone, {:activate, @event, @deal_objective})
    assert eventually(fn -> (objective(zone, @deal_objective) || %{})[:status] == :active end, 5_000)
    _ = collect_packets(300)
    m = creatures_of(zone, 68_238, {0.0, 0.0, 0.0}, 100_000.0) |> Enum.min_by(&dist(&1.entity.position, @shopper_place), fn -> nil end)
    {x, y, z} = m.entity.position
    Instance.player_moved(zone, guid, {x + 1.0, y, z}, {0.0, 0.0, 0.0})
    _ = zone_state(zone)
    Instance.cast_objective_ability(zone, guid, %{spell4_id: @price_bar, target_id: m.entity.guid, client_cast_id: 1})
    packets = collect_packets_for(1_000)
    IO.inspect(Enum.map(packets, &elem(&1, 0)) |> Enum.frequencies(), label: "ops 1s")
    {_kk} = {0}
    Process.sleep(2_500)
    packets2 = collect_packets_for(500)
    IO.inspect(Enum.map(packets2, &elem(&1, 0)) |> Enum.frequencies(), label: "ops after 2.5s")
    IO.inspect(objective(zone, @deal_objective), label: "obj")
    info = Instance.spell_state(zone, guid)
    IO.inspect(info && info.cooldowns, label: "cooldowns")
  end

  defp dist({x1, y1, z1}, {x2, y2, z2}), do: :math.sqrt((x1-x2)*(x1-x2)+(y1-y2)*(y1-y2)+(z1-z2)*(z1-z2))
end
