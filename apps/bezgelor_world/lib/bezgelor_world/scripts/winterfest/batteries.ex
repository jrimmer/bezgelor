defmodule BezgelorWorld.Scripts.Winterfest.Batteries do
  @moduledoc """
  BATTERIES NOT INCLUDED, the toy store's station of the SuperMall's public event 679 (Winterfest,
  world 3094): 22 Disenergized Toybots (Creature2 68226) stand in the store, and a recharge of each
  of them wins the station (objective 4581, count 22).

  The definition holds the station's lines: the ability (`abilities`, Spell4 80344 the client's
  Recharging Beam, cast at a toybot, one credit for every beam that reached one), the 250 s countdown
  (4509) beside it (`alongside`), which succeeds with the station (`succeed_with`) and may fail
  without failing the run (`may_fail`), and the invisible step 4482, which is not built. This module
  plays the rest:

    * **the boost.** The beam's own caster prerequisite (Spell4Prerequisites 37894: UnderSpell) asks
      for Spell4 80343, the client's "Battery Boost", which no unit of the store grants by its
      activation (the Battery Boost units, Creature2 70760, cast a Medic spell). The station
      therefore gives every member the boost while 4581 is active, and takes it off when the station
      ends or the run does: the ability is castable exactly as long as the station runs. Designed.
    * **a recharged toybot.** 4581 counts a beam, not which toybot it reached, so the station marks
      the toybot nearest the beam that no beam has reached yet and plays the client's own
      "Recharged - Toybot Change Display Name" (Spell4 77311) on it. Designed.
    * **the station's end.** With the 22nd toybot the client's "Toybots Start Knockdown" (Spell4
      77731) plays on the store's toybots, and the boost goes. The boost goes with the countdown too
      when the countdown fails: it is the station's ability, not a lasting buff of the store's.

  The toybots' 22 places are the run's instance document's (`instances/protostar-supermall.json`, PR
  #408); the station's own data (`BezgelorWorld.WinterfestStations`) holds its centre and spells. What
  is ours is in `docs/design/designed-values.md`, "The Winterfest mall stations".
  """

  use BezgelorWorld.Script, map: 3094

  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.WinterfestStations

  @event WinterfestStations.event()
  @station 4581
  @timer 4509

  @impl true
  def on_load(_ctx), do: {[], %{boosted: [], recharged: MapSet.new()}}

  # The station opened: every member gets the boost the beam's prerequisite asks for.
  @impl true
  def on_public_event_objective(@event, @station, :active, 0, ctx) do
    data = WinterfestStations.station(:batteries) || %{}
    members = for p <- Context.players(ctx), p.alive?, do: p.guid
    state = Context.state(ctx) || %{boosted: [], recharged: MapSet.new()}

    {for(guid <- members, do: {:apply_aura, guid, data[:boost_spell]}),
     %{state | boosted: Enum.uniq(members ++ state.boosted)}}
  end

  # A beam reached a toybot: the nearest one no beam has reached yet takes the client's recharged spell
  # (with the station's last toybot, the client's knockdown).
  def on_public_event_objective(@event, @station, :active, count, ctx) do
    data = WinterfestStations.station(:batteries) || %{}
    state = Context.state(ctx) || %{boosted: [], recharged: MapSet.new()}

    case unmarked_toybot(ctx, state.recharged) do
      nil ->
        :ok

      guid ->
        state = %{state | recharged: MapSet.put(state.recharged, guid)}
        done? = count >= (data[:toybots] || 0)

        {[{:apply_aura, guid, data[:recharged_spell]}] ++ knockdown(ctx, data, done?), state}
    end
  end

  # The station is done: the client's knockdown plays and the boost goes.
  def on_public_event_objective(@event, @station, status, _count, ctx)
      when status in [:succeeded, :failed] do
    data = WinterfestStations.station(:batteries) || %{}
    state = Context.state(ctx) || %{boosted: [], recharged: MapSet.new()}
    actions = knockdown(ctx, data, status == :succeeded)

    {actions ++ unboost(ctx, state), %{state | boosted: []}}
  end

  # The countdown ran out (4509): the station may go on (may_fail), but the beam's boost is a
  # station ability and goes with the countdown it was given for; a recharge that still comes in
  # wins the station and takes the rest with it.
  def on_public_event_objective(@event, @timer, status, _count, ctx)
      when status in [:succeeded, :failed] do
    state = Context.state(ctx) || %{boosted: [], recharged: MapSet.new()}
    {unboost(ctx, state), %{state | boosted: []}}
  end

  def on_public_event_objective(_event, _objective, _status, _count, _ctx), do: :ok

  # The run ended: nobody keeps the station's boost.
  @impl true
  def on_public_event_finish(@event, _result, ctx) do
    state = Context.state(ctx) || %{boosted: [], recharged: MapSet.new()}
    {unboost(ctx, state), %{state | boosted: []}}
  end

  def on_public_event_finish(_event, _result, _ctx), do: :ok

  defp unmarked_toybot(ctx, marked) do
    positions = for p <- Context.players(ctx), p.alive?, do: p.position

    ctx
    |> Context.creatures(toybot())
    |> Enum.reject(&MapSet.member?(marked, &1.guid))
    |> Enum.flat_map(fn toybot ->
      for position <- positions, do: {distance(toybot.position, position), toybot.guid}
    end)
    |> case do
      [] -> nil
      pairs -> pairs |> Enum.min_by(&elem(&1, 0)) |> elem(1)
    end
  end

  # The client's "Toybots Start Knockdown" on every toybot of the store, once.
  defp knockdown(ctx, data, true) do
    for toybot <- Context.creatures(ctx, toybot()),
        do: {:apply_aura, toybot.guid, data[:knockdown_spell]}
  end

  defp knockdown(_ctx, _data, false), do: []

  defp unboost(ctx, state) do
    data = WinterfestStations.station(:batteries) || %{}

    for guid <- Enum.uniq(state.boosted ++ Enum.map(Context.players(ctx), & &1.guid)),
        do: {:remove_aura, guid, data[:boost_spell]}
  end

  defp toybot, do: Map.get(WinterfestStations.station(:batteries) || %{}, :toybot) || 68_226

  defp distance({x1, y1, z1}, {x2, y2, z2}) do
    :math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2) + (z1 - z2) * (z1 - z2))
  end
end
