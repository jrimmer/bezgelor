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
      83400, the client's own "Player action bar" spell for this station) until the station is over;
    * the shoppers chase the carrier at #{5.0} m/s and, within #{3.0} m, take the plushie back: the
      aura goes and 4481 fails (it may fail, so the run itself goes on);
    * when the station is over — 4481 succeeded with its 260 s timer, or failed — the script gives the
      aura back and stops ticking. The win is the client's own timed objective: it succeeds with the
      plushie still in the carrier's hands, and 4645 succeeds with it (the definition's
      `succeed_with`).
  """
  use BezgelorWorld.Script, public_event: 679

  alias BezgelorWorld.Script.Context

  @event 679
  @gather 4618
  @protect 4481
  @possession 4645
  @drive_off 5122
  @plushie 68_308
  @shoppers [68_868, 68_869]
  @carry 83_400
  # How near the display a member takes the plushie, how near a shopper takes it back, and the
  # shoppers' pace (designed).
  @take_range 5.0
  @steal_range 3.0
  @shopper_speed 5.0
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

  @impl true
  def on_load(_ctx), do: {[{:timer, :tick, @tick_ms}], %{carrier: nil, over: false}}

  @impl true
  def on_timer(:tick, _data, ctx) do
    s = Context.state(ctx)

    cond do
      s.over ->
        :ok

      not open?(ctx) ->
        :ok

      over?(ctx) ->
        {end_actions(s, ctx), %{s | over: true, carrier: nil}}

      true ->
        {actions, s} = tick(s, ctx)
        {actions ++ [{:timer, :tick, @tick_ms}], s}
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  # -- a second of the station -----------------------------------------------------------

  defp tick(%{carrier: nil} = s, ctx) do
    case taker(ctx) do
      nil ->
        {chase(nil, ctx), s}

      %{guid: player} ->
        {[{:apply_aura, player, @carry} | chase(player, ctx)], %{s | carrier: player}}
    end
  end

  defp tick(%{carrier: carrier} = s, ctx) do
    case Context.player(ctx, carrier) do
      nil ->
        # The carrier left (or died): nobody holds the plushie any more.
        {{:public_event, :fail, @event, @protect} |> List.wrap(), %{s | carrier: nil}}

      player ->
        if shopper_at(player, ctx), do: taken(s, ctx), else: {chase(player, ctx), s}
    end
  end

  # A shopper reached the carrier: it takes the plushie back and the station's goal fails.
  defp taken(s, ctx) do
    {[
       {:remove_aura, s.carrier, @carry},
       {:public_event, :fail, @event, @protect} | chase(nil, ctx)
     ], %{s | carrier: nil}}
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
    Enum.any?(
      Context.creatures(ctx, @shoppers),
      &(Context.distance(&1.position, player.position) <= @steal_range)
    )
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

  # The station's own goal is the one that runs it: nothing happens until 4481 opens.
  defp open?(ctx) do
    with %{} = event <- BezgelorWorld.Zone.PublicEvents.get(ctx.z).events[@event] do
      event.objectives[@protect] && event.objectives[@protect].status == :active
    else
      _ -> false
    end
  end

  # The station is over: its goal succeeded (the 260 s ran out) or failed.
  defp over?(ctx) do
    with %{} = event <- BezgelorWorld.Zone.PublicEvents.get(ctx.z).events[@event] do
      status = fn id -> event.objectives[id] && event.objectives[id].status end
      status.(@protect) in [:succeeded, :failed] or status.(@gather) == :failed
    else
      _ -> true
    end
  end

  defp end_actions(s, _ctx) do
    for carrier <- List.wrap(s.carrier), do: {:remove_aura, carrier, @carry}
  end

  @doc "The station's optional drive-off goal."
  def drive_off, do: @drive_off

  @doc "The station's possession goal."
  def possession, do: @possession
end
