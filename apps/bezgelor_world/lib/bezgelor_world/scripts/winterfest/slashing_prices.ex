defmodule BezgelorWorld.Scripts.Winterfest.SlashingPrices do
  @moduledoc """
  The Slashing Prices station of the SuperMall (world 3094, public event 679): "Reprogram corrupted
  Protostar Price Bots before they drop prices too low" (4480, 15 of them), beside "Reprogram the
  bots before they do damage to Protostar's profits" (4646, five minutes) and "Save Protostar Store
  Employees near Corrupted Bots by reprogramming them" (4647, five battlebots, 3.5 minutes).

  The client's rows give the station: the pricing bot is Creature2 68863 and the battlebots whose
  employees 4647 saves are 68831; the spell both objectives ask for is Spell4 78051 ("WF14 - w3094 -
  Slashing Prices - Reprogram Pricing Bots"), a 2.5 s cast that the 679 definition puts on the
  tracker for 4480 and 4647 (`abilities`), and whose cast the engine credits on the bots it reached.
  Each bot carries nothing of its own: the hazard a corrupted bot zaps a shopper with is the client's
  Spell4 78060 ("WF14 - PE679 W3094 - Slashing Prices - Bot Hazard", a 2 m, 4 %-a-second hazard),
  and the spell a reprogrammed bot goes out with is the client's own 83443 ("W3094 - WF14 - Slashing
  Prices - Bot Explosion", whose DespawnUnit row is what removes it).

  What the client does not say, and what is designed here (`docs/design/designed-values.md`, "The
  SuperMall's stations"):

    * every 10 s while the station runs, each live price bot that has not been reprogrammed drops
      prices once (the station's own score, `drops`), and zaps a member within 3 m with the client's
      Bot Hazard (78060);
    * the profits are ruined once 200 drops have been made (ten ticks with the mall's twenty price
      bots): the station is lost, its count (4480) is failed, and the run ends as a failure -the
      engine's own rule for a Main objective that fails, as for the Deals station;
    * a reprogrammed bot plays the client's Bot Explosion (83443) and goes, so what has been
      reprogrammed cannot drop prices again;
    * out of time the five-minute goal (4646) fails and the script fails the count (4480), so the
      station ends and the spell comes off the tracker.

  Nothing is despawned when the station ends: only the bots that were reprogrammed go.
  """
  use BezgelorWorld.Script, spell: 78_051

  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Zone.PublicEvents

  @event 679
  @mall 3094
  @reprogram 4480
  @timer 4646
  @employees 4647
  @price_bot 68_863
  @battle_bot 68_831
  @reprogram_spell 78_051
  @hazard 78_060
  @bot_explosion 83_443
  # How often the unreprogrammed bots drop prices and zap whoever stands beside them (designed).
  @price_drop_ms 10_000
  # How far a bot's own hazard reaches (Spell4 78060's 2 m) and how near a shopper it will zap
  # (designed: a little wider than the spell, so the hazard lands).
  @zap_range 3.0
  # The drops that ruin Protostar's profits (designed: ten ticks with the mall's twenty price bots).
  @ruin_drops 200

  @doc "The Spell4 the station grants and counts (the engine credits its cast on the bots)."
  def reprogram_spell, do: @reprogram_spell

  @doc "The client's Spell4 a corrupted bot zaps a shopper with."
  def hazard_spell, do: @hazard

  @doc "The client's Spell4 a reprogrammed bot goes out with (its DespawnUnit row removes it)."
  def explosion_spell, do: @bot_explosion

  @doc "How often an unreprogrammed bot drops prices (ms)."
  def price_drop_ms, do: @price_drop_ms

  @doc "The drops that ruin the station's profits."
  def ruin_drops, do: @ruin_drops

  @doc "How near a corrupted bot a member is zapped (metres)."
  def zap_range, do: @zap_range

  # Only the mall's bots are the station's: a spell script loads in every zone.
  #
  # The bots the mall places are soldiers of a hostile faction (218), so they would fight the
  # shoppers that come to reprogram them; the station's bots are a hazard, not a fight (designed), so
  # they never aggro: the hazard is what the script zaps a shopper with.
  @impl true
  def on_load(%{world_id: @mall}),
    do:
      {passive() ++ [{:timer, :tick, @price_drop_ms}],
       %{drops: 0, reprogrammed: MapSet.new(), done: false}}

  defp passive, do: for(id <- [@price_bot, @battle_bot], do: {:set_flags, {:creature_id, id}, %{passive: true}})

  def on_load(_ctx), do: :ok

  # A member's reprogramming cast executed on the bots it reached: each is reprogrammed for good and
  # goes out with the client's own Bot Explosion. (The engine credits the station's count and the
  # employees' goal.)
  @impl true
  def on_cast(_caster, @reprogram_spell, targets, ctx) do
    s = Context.state(ctx) || %{drops: 0, reprogrammed: MapSet.new(), done: false}

    bots =
      for guid <- targets,
          %{creature_id: id, alive?: true} when id in [@price_bot, @battle_bot] <-
            Context.creature(ctx, guid),
          not MapSet.member?(s.reprogrammed, guid),
          do: guid

    if bots == [] do
      :ok
    else
      {Enum.map(bots, &{:cast, &1, @bot_explosion, :self}),
       %{s | reprogrammed: Enum.into(bots, s.reprogrammed)}}
    end
  end

  def on_cast(_caster, _spell, _targets, _ctx), do: :ok

  # Every ten seconds while the station runs: the unreprogrammed bots drop prices, and one standing
  # beside a member zaps it. A station that is over stops ticking.
  @impl true
  def on_timer(:tick, _data, ctx) do
    s = Context.state(ctx)

    cond do
      s == nil or s.done ->
        :ok

      over?(ctx) ->
        {end_actions(ctx) ++ [{:cancel_timer, :tick}], %{s | done: true}}

      true ->
        bots = unreprogrammed(ctx, s)
        drops = s.drops + length(bots)
        s = %{s | drops: drops}
        actions = zaps(ctx, bots) ++ [{:timer, :tick, @price_drop_ms}]

        if drops >= @ruin_drops do
          {[{:public_event, :fail, @event, @reprogram}] ++ [{:cancel_timer, :tick}],
           %{s | done: true}}
        else
          {actions, s}
        end
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  # -- the bots ----------------------------------------------------------------------------

  # The live price bots that have not been reprogrammed.
  defp unreprogrammed(ctx, s) do
    for bot <- Context.creatures(ctx, @price_bot),
        bot.alive?,
        not MapSet.member?(s.reprogrammed, bot.guid),
        do: bot
  end

  # A bot beside a member zaps it with the client's own hazard.
  defp zaps(ctx, bots) do
    members = Context.players(ctx)

    for bot <- bots,
        player = nearest(members, bot.position),
        player != nil,
        do: {:cast, bot.guid, @hazard, player.guid}
  end

  defp nearest(members, position) do
    members
    |> Enum.filter(&(&1.alive? and Context.distance(&1.position, position) <= @zap_range))
    |> Enum.min_by(&Context.distance(&1.position, position), fn -> nil end)
  end

  # -- the station's own state ---------------------------------------------------------------

  defp station_field(ctx, objective_id) do
    case events(ctx)[@event] do
      %{} = event -> with %{} = o <- event.objectives[objective_id], do: o.status
      _ -> nil
    end
  end

  defp events(ctx), do: PublicEvents.get(ctx.z).events

  # The station is over: its count is done, one of its goals ran out, or the run has finished and
  # left the events list.
  defp over?(ctx) do
    case events(ctx)[@event] do
      nil ->
        Map.has_key?(PublicEvents.get(ctx.z).last, @event)

      _ ->
        station_field(ctx, @reprogram) in [:succeeded, :failed] or
          station_field(ctx, @timer) == :failed
    end
  end

  # What ends the station: out of time, its count is failed. The count's own success has already
  # moved the run on.
  defp end_actions(ctx) do
    case {station_field(ctx, @timer), station_field(ctx, @reprogram)} do
      {:failed, :active} -> [{:public_event, :fail, @event, @reprogram}]
      _ -> []
    end
  end
end
