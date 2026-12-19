defmodule BezgelorWorld.Scripts.Winterfest.LastOneInStock do
  @moduledoc """
  The Last One in Stock station of the SuperMall (world 3094, public event 679): "Protect the last one
  in stock from frenzied shoppers" (4481, 260 s).

  The client's rows give the station, not its play: 4618 gathers the group at the showroom
  (`ParticipantsInTriggerVolume`), 4481 is the 260 s goal, 4645 "keep possession of the last Giggle
  me Gaffo" is the possession goal beside it, 5121 a 15 s "prepare yourself" step and 5122 "drive off
  other shoppers" (5) optional. Creature2 68308 is the plushie's own unit, standing on the showroom
  display; 68868 "Crazed Collector" and 68869 "Bargain Huntress" are the station's frenzied shoppers,
  placed in the station's area by the mall's instance document.

  What the client does not say, and what is designed here (`docs/design/designed-values.md`, "The
  Last One in Stock station"):

    * a member within #{5.0} m of the plushie takes it and carries the station's carry aura (Spell4
      83400, the client's own "Player action bar" spell for this station); taking it credits the
      definition's carry rule for the plushie (`credit.carry`, through `{:public_event, :carry, ...}`),
      which is what moves the possession goal 4645;
    * the carrier keeps it until the station is over, a shopper takes it back, or the carrier leaves
      the zone or dies; it is never taken twice while the station runs;
    * the shoppers chase the carrier at #{5.0} m/s and, within #{3.0} m, take the plushie back;
    * the station is lost — 4481 fails, and it is in the definition's `may_fail` so the mall run itself
      goes on to its last step — when a shopper takes the plushie back, when the carrier leaves the
      zone or dies, or when nobody has taken the plushie within #{30.0} s of the station opening. So
      the engine's own 260 s TimedWin only ever succeeds with the plushie still in a member's hands;
    * a shopper driven off (killed, which 5122 counts) is replaced while 5122 still asks for more, so
      five can be driven off although the mall places two;
    * when the station is over — 4481 succeeded with its 260 s timer, or failed — the script gives the
      aura back and stops ticking. 4645 succeeds with 4481 (the definition's `succeed_with`).
  """
  use BezgelorWorld.Script, public_event: 679

  alias BezgelorWorld.PublicEvent
  alias BezgelorWorld.Script.Context

  @event 679
  @protect 4481
  @possession 4645
  @drive_off 5122
  @plushie 68_308
  @shoppers [68_868, 68_869]
  @carry 83_400
  # How near the display a member takes the plushie, how near a shopper takes it back, the shoppers'
  # pace, how long the station waits for a member to take it, and where a replacement shopper runs in
  # (designed).
  @take_range 5.0
  @steal_range 3.0
  @shopper_speed 5.0
  @take_grace_ms 30_000
  # The station's area, 25 m out from the display, on the side the shoppers come from.
  @arrival {455.9, -885.2, 395.4}
  @tick_ms 1_000

  @doc "The Spell4 a carrier of the plushie holds."
  def carry_spell, do: @carry

  @doc "The unit that is the last Giggle-Me-Gaffo plushie."
  def plushie, do: @plushie

  @doc "The station's shoppers."
  def shoppers, do: @shoppers

  @doc "How near the display a member takes the plushie (metres)."
  def take_range, do: @take_range

  @doc "How near the carrier a shopper takes the plushie back (metres)."
  def steal_range, do: @steal_range

  @doc "The pace the station's shoppers chase the carrier at (metres per second)."
  def shopper_speed, do: @shopper_speed

  @doc "How long the station waits for a member to take the plushie (milliseconds)."
  def take_grace_ms, do: @take_grace_ms

  @doc "The station's possession goal."
  def possession, do: @possession

  @doc "The station's optional drive-off goal."
  def drive_off, do: @drive_off

  @impl true
  def on_load(_ctx),
    do: {[{:timer, :tick, @tick_ms}], %{carrier: nil, over: false, unheld_since: nil}}

  # Every second the timer is re-armed whatever the station is doing, so the script wakes again the
  # second 4481 opens (the run spends its first steps at the greeter with the station closed).
  @impl true
  def on_timer(:tick, _data, ctx) do
    s = Context.state(ctx)

    cond do
      s.over ->
        :ok

      not open?(ctx) ->
        # Closed: the station's own goal 4481 has not opened yet (the run is at an earlier station). The
        # shoppers stand where the mall placed them; one a group drives off before the station opens is
        # sent in again, so the optional five of 5122 can still be driven off once it does.
        {relief(ctx) ++ [{:timer, :tick, @tick_ms}], s}

      over?(ctx) ->
        {end_actions(s) ++ [{:despawn, {:spawned, :relief}}], %{s | over: true, carrier: nil}}

      true ->
        {actions, s} = tick(s, ctx)
        {actions ++ [{:timer, :tick, @tick_ms}], s}
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  # -- a second of the station -----------------------------------------------------------

  defp tick(%{carrier: nil} = s, ctx) do
    case taker(ctx) do
      %{guid: player} ->
        {[
           {:apply_aura, player, @carry},
           {:public_event, :carry, @event, {player, @plushie}} | chase(player, ctx)
         ], %{s | carrier: player, unheld_since: nil}}

      nil ->
        # Nobody holds the last one in stock: the station waits a while for a member to take it, and
        # loses it if nobody does.
        since = s.unheld_since || Context.now(ctx)

        if Context.now(ctx) - since >= @take_grace_ms,
          do: lost(s),
          else: {chase(nil, ctx) ++ relief(ctx), %{s | unheld_since: since}}
    end
  end

  defp tick(%{carrier: carrier} = s, ctx) do
    case Context.player(ctx, carrier) do
      nil ->
        # The carrier went: nobody holds the plushie any more.
        lost(s)

      %{alive?: false} ->
        lost(s)

      player ->
        if shopper_at(player, ctx),
          do: lost(s),
          else: {chase(player, ctx) ++ relief(ctx), s}
    end
  end

  # The station is lost: the goal fails (it is in the definition's `may_fail`, so the mall run goes on
  # to its last step) and the script stops ticking.
  defp lost(s) do
    {end_actions(s) ++
       [
         {:despawn, {:spawned, :relief}},
         {:public_event, :fail, @event, @protect}
       ], %{s | carrier: nil, over: true, unheld_since: nil}}
  end

  # The member who takes the plushie: the nearest live one at the display.
  defp taker(ctx) do
    case plushie_unit(ctx) do
      %{position: at} -> nearest(ctx, at, @take_range)
      _ -> nil
    end
  end

  defp plushie_unit(ctx) do
    case Context.creatures(ctx, @plushie) do
      [unit | _] -> unit
      _ -> nil
    end
  end

  defp nearest(ctx, at, range) do
    ctx
    |> Context.players()
    |> Enum.filter(& &1.alive?)
    |> Enum.filter(&(Context.distance(&1.position, at) <= range))
    |> Enum.min_by(&Context.distance(&1.position, at), fn -> nil end)
  end

  defp shopper_at(player, ctx) do
    Enum.any?(shoppers(ctx), &(Context.distance(&1.position, player.position) <= @steal_range))
  end

  # The shoppers walk at the carrier (at the display, when nobody carries it).
  defp chase(carrier, ctx) do
    at =
      case carrier do
        %{position: position} -> position
        _ -> plushie_unit(ctx) && plushie_unit(ctx).position
      end

    for shopper <- shoppers(ctx), at != nil do
      {:move_to, shopper.guid, at, @shopper_speed}
    end
  end

  defp shoppers(ctx), do: Enum.flat_map(@shoppers, &Context.creatures(ctx, &1))

  # A shopper driven off is replaced while the drive-off goal 5122 still asks for more, so five can be
  # driven off from the two the mall places. The replacement is the one of the two the goal has counted
  # fewest of, and it runs in from the station's area. While the station is still closed nothing has been
  # counted yet, so an even split of the two keeps the place stocked.
  defp relief(ctx) do
    case station(ctx, @drive_off) do
      %{status: :active, count: count} = o ->
        if count < PublicEvent.required(o), do: replenish(ctx, count), else: []

      %{status: :inactive} ->
        replenish(ctx, length(shoppers(ctx)))

      _ ->
        []
    end
  end

  defp replenish(ctx, count) do
    standing = shoppers(ctx)

    if length(standing) < length(@shoppers) do
      # A shopper of a kind none of is left is the one sent back, so the two the mall places stay two; a
      # replacement that is itself driven off is replaced by the kind the goal has counted fewest of.
      missing = Enum.reject(@shoppers, fn id -> Enum.any?(standing, &(&1.creature_id == id)) end)

      pick =
        if missing == [], do: Enum.at(@shoppers, rem(count, length(@shoppers))), else: hd(missing)

      [{:spawn, pick, @arrival, [tag: :relief]}]
    else
      []
    end
  end

  # -- the station's own state -------------------------------------------------------------

  # An objective of the running station (`nil` when the event does not run).
  defp station(ctx, id) do
    case BezgelorWorld.Zone.PublicEvents.get(ctx.z).events[@event] do
      %{} = event -> Map.get(event.objectives, id)
      _ -> nil
    end
  end

  defp status(ctx, id), do: with(%{} = o <- station(ctx, id), do: o.status)

  # The station's own goal is the one that runs it: nothing happens until 4481 opens.
  defp open?(ctx), do: status(ctx, @protect) == :active

  # The station is over: its goal succeeded (the 260 s ran out with the plushie held) or failed.
  defp over?(ctx), do: status(ctx, @protect) in [:succeeded, :failed]

  defp end_actions(s) do
    for carrier <- List.wrap(s.carrier), do: {:remove_aura, carrier, @carry}
  end
end
