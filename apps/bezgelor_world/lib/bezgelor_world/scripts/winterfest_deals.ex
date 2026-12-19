defmodule BezgelorWorld.Scripts.WinterfestDeals do
  @moduledoc """
  The Deals station of the SuperMall (world 3094, public event 679): "Use your PrICE Bar to freeze
  Deal Mobiles, then grab them before they're gone" (4476, 15 of them), with "Freeze and grab all the
  deals before the time runs out" (4543, two minutes, beside it and done with it).

  The client's rows give the station: the Deal Mobile is Creature2 68238 ("WF14 - Deals - Deal
  Mobile", whose own spell 77813 is the deal it hands over); the PrICE Bar is Spell4 80254 ("WF14 -
  Deals - Price Gun"), the ability the definition puts on the tracker for 4476, and what it casts on
  a mobile is 80259 ("WF14 - Deals - PrICE Freeze", a five-second crowd control, proxied by 80254).
  Activating a frozen mobile is what the definition credits (`credit.4476.activate`).

  What the client does not say, and what is designed here (`docs/design/designed-values.md`):

    * a mobile flees from the nearest member within #{30.0} m at #{4.0} m/s (a shopper runs faster) and
      stands once it is more than #{30.0} m away, so it is caught by closing in and freezing it rather
      than by chasing it;
    * a mobile carrying the freeze (Spell4 80259) stands still and keeps the freeze until the spell's
      own five seconds run out;
    * when the station's goal fails (its two-minute timer, 4543) or the count is done, the script
      stops: its timer ends and it leaves the run to the definition, which moves on to the next
      station. Nothing is despawned: the mall's units belong to the instance, and a run that plays the
      station again finds them where they stand.
  """
  use BezgelorWorld.Script, public_event: 679

  alias BezgelorWorld.Script.Context

  @event 679
  @deals 4476
  @timer 4543
  @mobile 68_238
  @freeze 80_259
  # How near a member draws a mobile, and the pace it runs away at (designed: slower than a player runs;
  # the bar's own reach is Spell4 80254's 10 m).
  @safe_distance 30.0
  @flee_speed 4.0
  @tick_ms 1_000

  @doc "The Spell4 a frozen Deal Mobile carries: the PrICE Bar's freeze."
  def freeze_spell, do: @freeze

  @doc "How far from a member a mobile stops running (metres)."
  def safe_distance, do: @safe_distance

  @impl true
  def on_load(_ctx), do: {[{:timer, :tick, @tick_ms}], %{done: false}}

  # Every second while the station runs: its mobiles flee from the members. A station that is done
  # (its count succeeded or its goal failed) stops ticking, and its mobiles stay where they stand.
  @impl true
  def on_timer(:tick, _data, ctx) do
    s = Context.state(ctx)

    cond do
      s.done -> :ok
      station_done?(ctx) -> {[{:cancel_timer, :tick}], %{s | done: true}}
      true -> {flee(ctx) ++ [{:timer, :tick, @tick_ms}], s}
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  # -- the mobiles' flight ---------------------------------------------------------------

  # Every live mobile that is not frozen runs from the nearest member while it is near enough.
  defp flee(ctx) do
    members = Context.players(ctx)

    for mobile <- Context.creatures(ctx, @mobile),
        mobile.alive?,
        not Context.creature_has_aura?(ctx, mobile.guid, @freeze),
        at = away(members, mobile.position),
        at != nil,
        do: {:move_to, mobile.guid, at, @flee_speed}
  end

  # Where a mobile runs to: directly away from the nearest member, far enough to be clear.
  defp away([], _position), do: nil

  defp away(members, position) do
    %{position: player} = Enum.min_by(members, &Context.distance(&1.position, position), fn -> nil end)
    {px, _, pz} = player
    {mx, my, mz} = position
    d = Context.distance(player, position)

    cond do
      d > @safe_distance -> nil
      d < 0.1 -> {mx + @safe_distance, my, mz}
      true -> {mx + (mx - px) / d * (@safe_distance - d), my, mz + (mz - pz) / d * (@safe_distance - d)}
    end
  end

  # -- the station's own state -------------------------------------------------------------

  # The station's objectives of a running event, by status (`nil` when the event does not run).
  defp station(ctx) do
    case BezgelorWorld.Zone.PublicEvents.get(ctx.z).events[@event] do
      %{} = event ->
        statuses = Enum.into(event.objectives, %{}, fn {id, o} -> {id, o.status} end)
        %{statuses: statuses}

      _ ->
        nil
    end
  end

  # The count is done or its goal failed: the station is over.
  defp station_done?(ctx) do
    case station(ctx) do
      %{statuses: %{@deals => status}} when status in [:succeeded, :failed] -> true
      %{statuses: %{@timer => :failed}} -> true
      _ -> false
    end
  end
end
