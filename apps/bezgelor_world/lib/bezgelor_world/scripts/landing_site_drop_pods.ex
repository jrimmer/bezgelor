defmodule BezgelorWorld.Scripts.LandingSiteDropPods do
  @moduledoc """
  The Granok mercenaries' drop pods at the Landing Site (Northern Wilds): every 68 s a pod
  lands on each of four spots, opens, and a Granok Mercenary (Creature2 11467) climbs out and
  runs off to join the camp, as retail plays it.

  One landing, from the pod's arrival:

    * 0 s: the NPC drop pod (13747) and its decal (14126) appear, both with the falling pod's
      visual (8897, `BezgelorData.CreatureVisualEffects`); the pod's StandState goes to 3;
    * 3.85 s: the pod's StandState goes to 0 (open);
    * 4 s: the mercenary appears in the pod and the spot's pod doors (13867) go to 3;
    * 7 s: the mercenary steps down out of the pod and runs (10 m/s) along its spot's spline
      (3360-3363), then the camp's (2818);
    * 25.7 s: the pod goes and the doors go to 4; 28 s the mercenary goes; 30 s the decal.

  The four spots start 0, 9.4, 10.9 and 12.2 s into the cycle. The world's own pod by the camp
  (13747 at 4125.5, -687.1, -5246.3) stays. Its fixed copies of the landing's units (four
  mercenaries patrolling 2818, pods and decals left standing on the spots) are loaded with their
  area, whenever a player comes; a sweep every 2 s removes those the script did not spawn.
  """
  use BezgelorWorld.Script, map: [426]

  alias BezgelorWorld.Script.Context

  @pod 13_747
  @decal 14_126
  @doors 13_867
  @mercenary 11_467
  @cycle_ms 68_300
  @camp_spline 2818
  @run_speed 10.0

  @sweep_ms 2_000

  # Each spot: pod {position, yaw (degrees)}, decal position, the mercenary's position in the pod,
  # its step down out of the pod, its spline, and the cycle offset.
  @spots [
    %{
      pod: {{4086.6, -683.0, -5217.7}, -56.9},
      decal: {4086.6, -681.0, -5217.7},
      mercenary: {4086.67, -676.46, -5217.73},
      step: [{4086.67, -678.95, -5217.73}, {4086.75, -678.81, -5217.86}, {4086.92, -678.75, -5218.0}, {4087.4, -679.5, -5218.18}],
      spline: 3360,
      offset_ms: 0
    },
    %{
      pod: {{4078.0, -682.1, -5203.7}, -71.7},
      decal: {4078.0, -680.1, -5203.7},
      mercenary: {4077.95, -675.41, -5203.67},
      step: [{4077.95, -677.98, -5203.67}, {4078.6, -677.75, -5204.09}, {4079.27, -678.51, -5204.23}],
      spline: 3361,
      offset_ms: 9_400
    },
    %{
      pod: {{4115.8, -684.0, -5215.0}, 3.9},
      decal: {4115.8, -682.0, -5215.0},
      mercenary: {4115.8, -677.8, -5215.38},
      step: [{4115.8, -679.97, -5215.38}, {4115.76, -679.95, -5215.45}, {4115.6, -680.45, -5215.66}, {4115.55, -680.55, -5216.01}],
      spline: 3362,
      offset_ms: 10_900
    },
    %{
      pod: {{4119.7, -681.1, -5193.9}, 27.7},
      decal: {4119.7, -679.1, -5193.9},
      mercenary: {4119.6, -674.6, -5194.2},
      step: [],
      spline: 3363,
      offset_ms: 12_200
    }
  ]

  @doc "The four landing spots."
  def spots, do: @spots

  @doc "The mercenary's whole run: the step down, its spot's spline, then the camp's."
  def run(spot), do: spot.step ++ spline_points(spot.spline) ++ spline_points(@camp_spline)

  defp spline_points(id),
    do: for(n <- BezgelorData.Store.get_spline_nodes(id), do: {n.position0 / 1, n.position1 / 1, n.position2 / 1})

  @impl true
  def on_load(_ctx), do: {[{:timer, :cycle, 2_000}, {:timer, :sweep, @sweep_ms}], %{}}

  @impl true
  # ponytail: a 2 s poll; a hook on area-loaded spawns would remove them as they come.
  def on_timer(:sweep, _data, ctx), do: [{:timer, :sweep, @sweep_ms} | for(guid <- fixed_copies(ctx), do: {:despawn, guid})]

  def on_timer(:cycle, _data, _ctx) do
    [{:timer, :cycle, @cycle_ms} | for({spot, i} <- Enum.with_index(@spots), do: {:timer, {:land, i}, max(spot.offset_ms, 1)})]
  end

  def on_timer({:land, i}, _data, _ctx) do
    spot = Enum.at(@spots, i)
    {pos, yaw} = spot.pod

    [
      {:spawn, @pod, pos, %{yaw: rad(yaw), tag: tag(:pod, i)}},
      {:spawn, @decal, spot.decal, %{yaw: rad(yaw), tag: tag(:decal, i), faction: 219}},
      {:stand_state, {:spawned, tag(:pod, i)}, 3},
      {:timer, {:open, i}, 3_850},
      {:timer, {:out, i}, 4_000},
      {:timer, {:run, i}, 7_000},
      {:timer, {:pod_gone, i}, 25_700},
      {:timer, {:mercenary_gone, i}, 28_000},
      {:timer, {:decal_gone, i}, 30_000}
    ]
  end

  def on_timer({:open, i}, _data, _ctx), do: [{:stand_state, {:spawned, tag(:pod, i)}, 0}]

  def on_timer({:out, i}, _data, ctx) do
    spot = Enum.at(@spots, i)
    {_pos, yaw} = spot.pod
    [{:spawn, @mercenary, spot.mercenary, %{yaw: rad(yaw), tag: tag(:mercenary, i), faction: 171}} | doors(ctx, spot, 3)]
  end

  def on_timer({:run, i}, _data, _ctx) do
    spot = Enum.at(@spots, i)
    [{:patrol, {:spawned, tag(:mercenary, i)}, run(spot), %{speed: @run_speed, mode: :cyclic}}]
  end

  def on_timer({:pod_gone, i}, _data, ctx),
    do: [{:despawn, {:spawned, tag(:pod, i)}} | doors(ctx, Enum.at(@spots, i), 4)]

  def on_timer({:mercenary_gone, i}, _data, _ctx), do: [{:despawn, {:spawned, tag(:mercenary, i)}}]
  def on_timer({:decal_gone, i}, _data, _ctx), do: [{:despawn, {:spawned, tag(:decal, i)}}]
  def on_timer(_name, _data, _ctx), do: :ok

  @doc false
  # The world's fixed mercenaries and decals, and its pods standing on a landing spot, that this
  # script did not spawn.
  def fixed_copies(ctx) do
    mine = ctx.spawned |> Map.values() |> List.flatten() |> MapSet.new()
    spots = for %{pod: {pos, _}} <- @spots, do: pos

    for id <- [@mercenary, @decal, @pod],
        c <- Context.creatures(ctx, id),
        not MapSet.member?(mine, c.guid),
        id != @pod or Enum.any?(spots, &(Context.distance(&1, c.position) <= 3.0)),
        do: c.guid
  end

  # The spot's pod doors: the door unit nearest its pod (within 5 m).
  defp doors(ctx, %{pod: {pos, _}}, stand_state) do
    ctx
    |> Context.creatures(@doors)
    |> Enum.filter(&(Context.distance(&1.position, pos) <= 5.0))
    |> Enum.map(&{:stand_state, &1.guid, stand_state})
  end

  defp tag(kind, i), do: :"landing_#{kind}_#{i}"
  defp rad(degrees), do: degrees * :math.pi() / 180
end
