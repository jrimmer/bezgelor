defmodule BezgelorWorld.LiveEvents.TmpProbe2Test do
  use BezgelorWorld.ScriptCase, async: false
  @moduletag timeout: 300_000

  alias BezgelorWorld.Zone.{Instance, PublicEvents}
  alias BezgelorWorld.Scripts.Winterfest.Deals

  @event 679
  @mall 3094
  @deal_objective 4476
  @timer_objective 4543
  @price_bar 80_254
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

  test "probe timeout" do
    zone = zone()
    conn = connection()
    _p = enter(zone, conn, position: @shopper_place, id: @player_id, health: 100_000_000)
    assert :ok = activity(zone, {:start, @event, :zone})
    assert eventually(fn -> running(zone) end, 5_000)
    assert :ok = activity(zone, {:activate, @event, @deal_objective})
    assert eventually(fn -> (objective(zone, @deal_objective) || %{})[:status] == :active end, 5_000)
    assert eventually(fn -> (objective(zone, @timer_objective) || %{})[:status] == :active end, 5_000)

    :sys.replace_state(Instance.via_tuple(elem(zone, 0), elem(zone, 1)), fn state ->
      events = PublicEvents.get(state)
      event = events.events[@event]
      o = event.objectives[@timer_objective]
      event = %{event | objectives: Map.put(event.objectives, @timer_objective, %{o | activated_at: o.activated_at - 120_001})}
      %{state | public_events: %{events | events: Map.put(events.events, @event, event)}}
    end)

    for i <- 1..10 do
      Process.sleep(300)
      st = zone_state(zone)
      IO.inspect({i, (objective(zone, @timer_objective) || %{})[:status], (objective(zone, @deal_objective) || %{})[:status], Map.keys(PublicEvents.get(st).last), script_state(zone, "Deals")}, label: "tick")
    end
  end
end
