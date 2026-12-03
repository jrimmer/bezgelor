defmodule BezgelorWorld.Scripts.LandingSiteDropPodsTest do
  @moduledoc """
  The Granok mercenaries' drop pods at the Landing Site (`BezgelorWorld.Scripts.LandingSiteDropPods`):
  a landing's steps, the mercenary's run, the sweep of the world's fixed copies and the
  `stand_state` script action.
  """
  use BezgelorWorld.ScriptCase, async: false
  import Bitwise
  @moduletag :no_client_data

  alias BezgelorWorld.Scripts.LandingSiteDropPods

  @pod 13_747
  @decal 14_126
  @mercenary 11_467
  @camp_pod_at {4125.5, -687.1, -5246.3}
  @needs_client_data not BezgelorData.DataDir.available?() && "needs the extracted client data"

  setup do
    zone = start_zone(scripts: [{:map, :all, LandingSiteDropPods, nil}])
    # The test fires the timers itself.
    %{id: id} = script(zone, "LandingSiteDropPods")
    hold_timers(zone, id, 0)
    spot = hd(LandingSiteDropPods.spots())
    {pod_at, _yaw} = spot.pod
    {:ok, zone: zone, spot: spot, pod_at: pod_at}
  end

  defp one(zone, creature_id, at, range \\ 0.5) do
    case creatures_of(zone, creature_id, at, range) do
      [%{entity: %{guid: guid}}] -> guid
      other -> flunk("expected one #{creature_id} at #{inspect(at)}, got #{length(other)}")
    end
  end

  # ServerEntityStandState: unit 32 bits, then the state in 4 bits.
  defp stand_state_sent?(guid, value) do
    eventually(
      fn ->
        receive do
          {:sent, :server_entity_stand_state, <<^guid::little-32, b, _::binary>>, _} -> (b &&& 0xF) == value
        after
          0 -> false
        end
      end,
      2_000
    )
  end

  @tag skip: @needs_client_data
  test "a landing: pod and decal, the pod opens, the mercenary climbs out and runs, all go", %{
    zone: zone,
    spot: spot,
    pod_at: pod_at
  } do
    enter(zone, connection(), position: pod_at, health: 10_000)
    collect_packets(200)

    trigger(zone, "LandingSiteDropPods", :on_timer, [{:land, 0}, nil])
    pod = one(zone, @pod, pod_at)
    _decal = one(zone, @decal, spot.decal)
    assert stand_state_sent?(pod, 3)

    trigger(zone, "LandingSiteDropPods", :on_timer, [{:open, 0}, nil])
    assert stand_state_sent?(pod, 0)

    trigger(zone, "LandingSiteDropPods", :on_timer, [{:out, 0}, nil])
    _mercenary = one(zone, @mercenary, spot.mercenary)

    trigger(zone, "LandingSiteDropPods", :on_timer, [{:run, 0}, nil])
    first_step = hd(spot.step)
    assert_action(zone, {:patrol, {:spawned, :landing_mercenary_0}, [^first_step | _], %{speed: 10.0}})

    for step <- [:pod_gone, :mercenary_gone, :decal_gone],
        do: trigger(zone, "LandingSiteDropPods", :on_timer, [{step, 0}, nil])

    assert eventually(fn -> creatures_of(zone, @pod, pod_at, 0.5) == [] end, 2_000)
    assert eventually(fn -> creatures_of(zone, @mercenary, spot.mercenary, 50.0) == [] end, 2_000)
    assert eventually(fn -> creatures_of(zone, @decal, spot.decal, 0.5) == [] end, 2_000)
  end

  @tag skip: @needs_client_data
  test "the cycle lands the four spots at their offsets and comes back every 68.3 s", %{zone: zone} do
    trigger(zone, "LandingSiteDropPods", :on_timer, [:cycle, nil])
    assert_action(zone, {:timer, :cycle, 68_300})

    for {spot, i} <- Enum.with_index(LandingSiteDropPods.spots()) do
      ms = max(spot.offset_ms, 1)
      assert_action(zone, {:timer, {:land, ^i}, ^ms})
    end
  end

  @tag skip: @needs_client_data
  test "the sweep removes the world's fixed copies, not the landing's units nor the camp's pod", %{
    zone: zone,
    spot: spot,
    pod_at: pod_at
  } do
    # The landing's own pod.
    trigger(zone, "LandingSiteDropPods", :on_timer, [{:land, 0}, nil])
    landing_pod = one(zone, @pod, pod_at)

    # The world's: a mercenary, a decal and a pod on another spot, and the camp's pod.
    {other_pod_at, _} = Enum.at(LandingSiteDropPods.spots(), 1).pod
    {:ok, _} = Instance.spawn_creature(zone, @mercenary, {4112.27, -688.93, -5264.23})
    {:ok, _} = Instance.spawn_creature(zone, @decal, Enum.at(LandingSiteDropPods.spots(), 1).decal)
    {:ok, _} = Instance.spawn_creature(zone, @pod, other_pod_at)
    {:ok, camp_pod} = Instance.spawn_creature(zone, @pod, @camp_pod_at)

    trigger(zone, "LandingSiteDropPods", :on_timer, [:sweep, nil])

    assert eventually(fn -> creatures_of(zone, @mercenary, {4112.27, -688.93, -5264.23}, 1.0) == [] end, 2_000)
    assert eventually(fn -> creatures_of(zone, @pod, other_pod_at, 0.5) == [] end, 2_000)
    assert [%{entity: %{guid: ^landing_pod}}] = creatures_of(zone, @pod, pod_at, 0.5)
    assert [%{entity: %{guid: ^camp_pod}}] = creatures_of(zone, @pod, @camp_pod_at, 0.5)
    # The landing's own decal is still there; the world's on the other spot is gone.
    assert [_] = creatures_of(zone, @decal, spot.decal, 0.5)
    assert creatures_of(zone, @decal, Enum.at(LandingSiteDropPods.spots(), 1).decal, 0.5) == []
  end

  @tag skip: @needs_client_data
  test "the mercenary's run: the step down, its spot's spline, then the camp's (2818)" do
    for spot <- LandingSiteDropPods.spots() do
      run = LandingSiteDropPods.run(spot)
      spline = for n <- BezgelorData.Store.get_spline_nodes(spot.spline), do: {n.position0 / 1, n.position1 / 1, n.position2 / 1}
      camp = for n <- BezgelorData.Store.get_spline_nodes(2818), do: {n.position0 / 1, n.position1 / 1, n.position2 / 1}

      assert spline != [] and camp != []
      assert run == spot.step ++ spline ++ camp
      # The spline starts where the step down out of the pod ends.
      from = List.last(spot.step) || spot.mercenary
      assert dist(from, hd(spline)) < 3.0
    end
  end

  defp dist({a, b, c}, {x, y, z}), do: :math.sqrt((a - x) ** 2 + (b - y) ** 2 + (c - z) ** 2)
end
