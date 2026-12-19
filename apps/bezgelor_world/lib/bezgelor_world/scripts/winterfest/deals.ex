defmodule BezgelorWorld.Scripts.Winterfest.Deals do
  @moduledoc """
  The Deals station of the SuperMall (world 3094, public event 679): "Use your PrICE Bar to freeze
  Deal Mobiles, then grab them before they're gone" (4476, 15 of them), with "Freeze and grab all the
  deals before the time runs out" (4543, two minutes, beside it and done with it).

  The client's rows give the station: the Deal Mobile is Creature2 68238 ("WF14 - Deals - Deal
  Mobile", whose own spell 77813 is the deal it hands over); the PrICE Bar is Spell4 80254 ("WF14 -
  Deals - Price Gun"), the ability the 679 definition puts on the tracker for 4476; its one row is a
  Proxy that casts 80259 ("WF14 - Deals - PrICE Freeze", CCState 2 for two seconds) on what the bar
  reached, gated on the target not already carrying it (Prerequisite 37851). Activating a frozen
  mobile is what the definition credits (`credit.4476.activate`), and the engine credits the bar's
  cast on the mobile through the definition's `abilities` entry.

  The bar's own Proxy row does not land here: the Deal Mobile stands in the Friendly To All faction
  (219) that players cannot fight, so the engine's crowd-control rule refuses a player's spell on it.
  The script therefore puts the client's freeze (80259) on the mobile the bar reached, as the mobile's
  own cast, which is what makes the freeze visible on the unit and lets it stand.

  A press freezes one mobile. The bar is a 3 s channel whose pulse is 250 ms, so `on_cast` runs up to
  twelve times for one key press; it takes only the mobile the press named and only while that mobile
  does not already carry the freeze, so one press is one deal. The freeze is held for the client
  spell's own 2 s (`Spell4` 80259's `duration`; the effect row's `durationTime` is 5 s, and the
  client's spell is the shorter, so the script ends it on its own timer rather than leaving the aura
  until the row runs out).

  What the client does not say, and what is designed here (`docs/design/designed-values.md`, "The
  SuperMall's stations"):

    * a mobile flees from the nearest member within 30 m at 4 m/s (a shopper runs faster) and stands
      once it is more than 30 m away, so it is caught by closing in and freezing it rather than by
      chasing it;
    * a mobile carrying the freeze stands still for the spell's two seconds;
    * the station is over when its count succeeds or its two-minute goal (4543) runs out. The count's
      success moves the run on through the definition's `sequence` by itself. Out of time the station
      is lost: the script fails its count (4476), and the engine's own rule for a Main objective that
      fails ends the run as a failure, so the bar comes off the tracker and nothing is left open.
      Nothing is despawned: the mall's units belong to the instance, and a run that plays the station
      again finds them where they stand.
  """
  use BezgelorWorld.Script, spell: 80_254

  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Zone.PublicEvents

  @event 679
  @mall 3094
  @deals 4476
  @timer 4543
  @deals_mobile 68_238
  @bar 80_254
  @freeze 80_259
  # How near a member draws a mobile, and the pace it runs away at (designed: slower than a player
  # runs; the bar's own reach is Spell4 80254's 10 m).
  @safe_distance 30.0
  @flee_speed 4.0
  @tick_ms 1_000
  @freeze_ms 2_000

  @doc "The Spell4 the PrICE Bar freezes a Deal Mobile with."
  def freeze_spell, do: @freeze

  @doc "How long the freeze holds a mobile: the client spell's own duration (ms)."
  def freeze_ms, do: @freeze_ms

  @doc "The Spell4 the station puts on the tracker and the script answers."
  def price_bar, do: @bar

  @doc "How far from a member a mobile stops running (metres)."
  def safe_distance, do: @safe_distance

  @doc "The pace a fleeing mobile runs at (metres per second)."
  def flee_speed, do: @flee_speed

  # The mobiles flee while the station runs, in the mall only: a spell script loads in every zone, and
  # only the mall's Deal Mobiles are the station's.
  @impl true
  def on_load(%{world_id: @mall}), do: {[{:timer, :tick, @tick_ms}], %{done: false, frozen: %{}}}

  def on_load(_ctx), do: :ok

  # The bar's cast executed: the mobile the press named carries the client's freeze and stands until
  # the spell's two seconds are up, when the script's thaw timer takes it off again.
  @impl true
  def on_cast(_caster, @bar, targets, ctx) do
    s = Context.state(ctx) || %{done: false, frozen: %{}}

    case Enum.find(Enum.take(targets, 1), fn guid ->
           match?(%{creature_id: @deals_mobile}, Context.creature(ctx, guid)) and
             not frozen?(ctx, s, guid)
         end) do
      nil ->
        :ok

      guid ->
        {[{:apply_aura, guid, @freeze, guid}, {:timer, {:thaw, guid}, @freeze_ms}],
         %{s | frozen: Map.put(s.frozen, guid, Context.now(ctx) + @freeze_ms)}}
    end
  end

  def on_cast(_caster, _spell, _targets, _ctx), do: :ok

  # A frozen mobile thaws: the freeze comes off it and the script forgets it.
  @impl true
  def on_timer({:thaw, guid}, _data, ctx) do
    s = Context.state(ctx)

    case s do
      %{frozen: frozen} ->
        {[{:remove_aura, guid, @freeze}], %{s | frozen: Map.delete(frozen, guid)}}

      _ ->
        :ok
    end
  end

  # Every second while the station runs: its mobiles flee from the members. A station that is over
  # stops ticking, and its mobiles stay where they stand.
  @impl true
  def on_timer(:tick, _data, ctx) do
    s = Context.state(ctx)

    cond do
      s == nil or s.done -> :ok
      over?(ctx) -> {end_actions(ctx) ++ [{:cancel_timer, :tick}], %{s | done: true}}
      true -> {flee(ctx, s) ++ [{:timer, :tick, @tick_ms}], s}
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  # A mobile is frozen while the script's own clock says so or while the aura still stands.
  # (The clock is monotonic milliseconds, which are usually negative, so the map is asked whether it
  # holds the unit at all rather than comparing a default of 0 against it.)
  defp frozen?(ctx, s, guid) do
    case Map.fetch(s.frozen, guid) do
      {:ok, until} when until > 0 -> until > Context.now(ctx)
      _ -> Context.creature_has_aura?(ctx, guid, @freeze)
    end
  end

  # -- the mobiles' flight ---------------------------------------------------------------

  # Every live mobile that is not frozen runs from the nearest member while it is near enough.
  defp flee(ctx, s) do
    members = Context.players(ctx)

    for mobile <- Context.creatures(ctx, @deals_mobile),
        mobile.alive?,
        not frozen?(ctx, s, mobile.guid),
        at = away(members, mobile.position),
        at != nil,
        do: {:move_to, mobile.guid, at, @flee_speed}
  end

  # Where a mobile runs to: directly away from the nearest member, far enough to be clear.
  defp away([], _position), do: nil

  defp away(members, position) do
    %{position: player} =
      Enum.min_by(members, &Context.distance(&1.position, position), fn -> nil end)

    {px, _, pz} = player
    {mx, my, mz} = position
    d = Context.distance(player, position)

    cond do
      d > @safe_distance ->
        nil

      d < 0.1 ->
        {mx + @safe_distance, my, mz}

      true ->
        {mx + (mx - px) / d * (@safe_distance - d), my, mz + (mz - pz) / d * (@safe_distance - d)}
    end
  end

  # -- the station's own state -------------------------------------------------------------

  # An objective's status of the running event (`nil` when the event does not run or has no such one).
  defp station_field(ctx, objective_id) do
    case events(ctx)[@event] do
      %{} = event ->
        with %{} = o <- event.objectives[objective_id], do: o.status

      _ ->
        nil
    end
  end

  defp events(ctx), do: PublicEvents.get(ctx.z).events

  # The station is over: its count is done, its goal ran out, or the run has finished and left the
  # events list (the definition's own count succeeded and the run moved on, or the event ended).
  defp over?(ctx) do
    case events(ctx)[@event] do
      nil ->
        Map.has_key?(PublicEvents.get(ctx.z).last, @event)

      _ ->
        station_field(ctx, @deals) in [:succeeded, :failed] or
          station_field(ctx, @timer) == :failed
    end
  end

  # What ends the station: out of time, its count is failed (the bar comes off the tracker and the
  # engine ends the run as a failure, the definition's own rule for a Main objective that fails);
  # otherwise the count's own success has already moved the run on.
  defp end_actions(ctx) do
    case {station_field(ctx, @timer), station_field(ctx, @deals)} do
      {:failed, :active} -> [{:public_event, :fail, @event, @deals}]
      _ -> []
    end
  end
end
