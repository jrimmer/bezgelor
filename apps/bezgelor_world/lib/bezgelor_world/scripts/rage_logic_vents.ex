defmodule BezgelorWorld.Scripts.RageLogicVents do
  @moduledoc """
  The fire that comes out of the pipes of Rage Logic's factory (world 1627; GitHub #356).

  Three of the factory's pipes end in a hinged vent. Every 12.5 s it swings open, flames shoot out of it for 6 s, and it shuts
  again. The numbers are the client's, of Creature2 44172 "Wall Pressure Valve" and its spells: On (43808) draws the red wedge
  after 1.5 s, sets off Burn (43920, half the maximum health, in a cone of 18 m) every 500 ms from 2 s on and ends after 7.5 s
  with Off (43820), which casts On again 5 s later. Burn hits the players in the cone, whichever faction they are of.

  A vent is two units: its lid, a door bound to the vent of the client's map (the client tells the prop by a signal of its own,
  which the server does not send), and the valve, which casts and is not drawn. The valve stands 1.5 m before the lid, on the
  floor: there the three sightings of a "Pressure Valve" are. A run from the retail game shows the vents at work:
  https://www.youtube.com/watch?v=FTnnJb4gIVo&t=577s and &t=616s. That all three go off together is a guess.
  """
  use BezgelorWorld.Script, map: 1627

  alias BezgelorWorld.Script.Context

  @valve 44_172
  @invisible 21_526
  @lid 22_494
  @lid_display 24_987
  @door 4

  @on 43_808
  @off 43_820
  @burn 43_920
  @cycle_ms 12_500
  @open_ms 1_500
  @shut_ms 7_500
  # On's Proxy row for Burn: delayTime 2000, tickTime 500, durationTime 5500.
  @burns_ms Enum.map(0..10, &(2_000 + &1 * 500))

  # The factory's layout (STR_JaggedRockMine_009), which the map places as this prop.
  @layout 1_346_535

  # {prop of the layout, its place, its rotation (yaw, pitch, roll in degrees), the floor before it, the way out of the pipe}
  @vents [
    {600, {96.24, -810.93, 178.0}, {104.1, -0.6, -90.9}, {95.86, -816.4, 176.55}, 14.5},
    {602, {22.16, -811.99, -68.67}, {-123.0, 1.7, -95.4}, {21.34, -815.9, -67.41}, 147.0},
    {605, {17.41, -811.99, 16.15}, {140.4, 1.7, -95.4}, {16.26, -815.9, 15.19}, 50.0}
  ]

  @impl true
  def on_load(_ctx) do
    spawns =
      for {prop, at, {yaw, pitch, roll}, floor, out} <- @vents,
          action <- [
            {:spawn, @lid, at,
             %{
               entity_type: @door,
               tag: :lids,
               display_info: @lid_display,
               active_prop_id: Bitwise.bsl(prop, 32) + @layout,
               yaw: radians(yaw),
               pitch: radians(pitch),
               roll: radians(roll)
             }},
            {:spawn, @valve, floor,
             %{tag: :valves, display_info: @invisible, yaw: radians(out), keep_height: true}}
          ],
          do: action

    {spawns ++ [{:timer, :fire, @cycle_ms}], %{}}
  end

  @impl true
  def on_timer(:fire, _data, ctx) do
    # Off and Burn are this script's timers: a repeating proxy of the server's begins before its row's delay is over, and would
    # burn before the vent is open.
    flames =
      for valve <- Context.spawned(ctx, :valves),
          do: {:cast, valve, @on, valve, hold_facing: true, skip_proxies: [@off, @burn]}

    burns = for ms <- @burns_ms, do: {:timer, {:burn, ms}, ms}

    flames ++
      burns ++ [{:timer, :open, @open_ms}, {:timer, :shut, @shut_ms}, {:timer, :fire, @cycle_ms}]
  end

  def on_timer({:burn, _ms}, _data, ctx),
    do:
      for(
        valve <- Context.spawned(ctx, :valves),
        do: {:cast, valve, @burn, valve, hold_facing: true}
      )

  def on_timer(:open, _data, _ctx), do: [{:door, {:spawned, :lids}, :open}]
  def on_timer(:shut, _data, _ctx), do: [{:door, {:spawned, :lids}, :close}]
  def on_timer(_name, _data, _ctx), do: :ok

  defp radians(degrees), do: degrees * :math.pi() / 180
end
