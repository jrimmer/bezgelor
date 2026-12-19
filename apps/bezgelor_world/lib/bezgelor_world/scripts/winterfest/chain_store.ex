defmodule BezgelorWorld.Scripts.Winterfest.ChainStore do
  @moduledoc """
  CHAIN STORE, the SuperMall's public event 679 (Winterfest, world 3094): a room of swinging
  chains and patrolling chain bots, fourteen trinkets to collect (objective 4479, count 14) and a
  rule that a catch ends the store's attempt (4540, "Don't get hit by a Chain Anchor or a
  Protostar Chainbot").

  The client's rows give the store: the trinkets (Creature2 68214, the Chain Store Tchotchke, whose
  collect spell is 83653), the Chain Anchor (68245) and the Protostar Chainbot (68150) with their
  Chained spells (77322 orange, 77324 bot). The run's instance document places none of them, so the
  station's own data places the 14 trinkets, 3 anchors and 2 bots (`designed_public_event_stations.json`).

  What the client does not say, and what is designed here (`docs/design/designed-values.md`,
  "The Winterfest mall stations"):

    * a trinket is collected by using it; the definition credits 4479 for Creature2 68214, so the
      engine counts it, and this module only plays the client's own collect spell as the visual of
      the collection (designed: the client's spell is the trinket's, not a unit's own cast);
    * every `anchor_period_ms` (2 s) the chains sweep: a live member within `anchor_reach`
      (3.5 m) of an anchor or a bot is caught, the Chained spell of the unit that caught them
      plays, and 4540 fails;
    * a catch fails the store's attempt: the lose rule (4540) and the goal (4479) fail together, so
      the station ends and the run moves on (both are `may_fail`). Failing is chosen over resetting
      the count: the engine counts a trinket once per member, so a reset would leave the member's
      already used trinkets uncountable and the store unwinnable. Retail's own punishment is not
      captured.
    * the lose rule is failed once: a member still standing by a chain cannot fail it again.
  """

  use BezgelorWorld.Script, map: 3094

  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.WinterfestStations

  @event WinterfestStations.event()
  @chain_store 4479
  @lose_rule 4540
  # A chain bot's round about its post: 8 m square, 2.5 m/s (designed; a shopper walks faster).
  @round_radius 8.0
  @round_speed 2.5

  @impl true
  def on_load(_ctx), do: {[], %{caught?: false, sweeps: 0}}

  # A trinket's own use (`ClientActivateUnit`, `:plain`): the client's collect spell plays and 4479
  # counts the trinket. A `ClientActivateUnitCast` activation is the engine's own credit (the
  # definition's `credit`), so the script leaves that one alone; the spell's visual is the cast's.
  @impl true
  def on_activate(_player, %{creature_id: creature_id} = unit, :plain, _ctx) do
    data = WinterfestStations.station(:chain_store) || %{}

    if creature_id == data[:trinket],
      do: [
        {:visual, unit.guid, data[:collect_spell]},
        {:public_event, :advance, @event, @chain_store, 1}
      ],
      else: :ok
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  # The station opened: the chains start sweeping, the chain bots walk their rounds, and a
  # previous attempt's loss no longer counts.
  @impl true
  def on_public_event_objective(@event, @chain_store, :active, count, ctx)
      when count == 0 do
    state = Context.state(ctx) || %{caught?: false, sweeps: 0, walked?: false}
    data = WinterfestStations.station(:chain_store) || %{}

    # (the sweep goes on once, at the first count the store counts; the bots walk their rounds once)
    case state do
      %{walked?: true} ->
        :ok

      _ ->
        {[{:timer, :chain_sweep, data[:anchor_period_ms] || 2_000} | rounds(ctx, data)],
         Map.merge(state, %{caught?: false, walked?: true})}
    end
  end

  def on_public_event_objective(@event, @chain_store, :active, _count, _ctx), do: :ok

  # Collected, or out of time: the chains stop and the bots stand where they are.
  def on_public_event_objective(@event, @chain_store, status, _count, ctx)
      when status in [:succeeded, :failed] do
    data = WinterfestStations.station(:chain_store) || %{}

    stops = for unit <- chains(ctx, data), do: {:stop, unit.guid}
    [{:cancel_timer, :chain_sweep} | stops]
  end

  # Caught: the store's attempt is over. The goal fails with the lose rule, so the station ends
  # and the run moves on (4479 and 4540 are `may_fail`); the chains stop with it.
  def on_public_event_objective(@event, @lose_rule, :failed, _count, ctx) do
    state = Context.state(ctx) || %{caught?: false, sweeps: 0}
    data = WinterfestStations.station(:chain_store) || %{}

    stops = for unit <- chains(ctx, data), do: {:stop, unit.guid}

    {[{:public_event, :fail, @event, @chain_store}, {:cancel_timer, :chain_sweep} | stops],
     %{state | caught?: true}}
  end

  def on_public_event_objective(_event, _objective, _status, _count, _ctx), do: :ok

  @impl true
  def on_timer(:chain_sweep, _data, ctx) do
    state = Context.state(ctx) || %{caught?: false, sweeps: 0}
    data = WinterfestStations.station(:chain_store) || %{}
    reached = chains(ctx, data)

    caught =
      for player <- Context.players(ctx),
          player.alive?,
          hit = hit_by(data, player.position, reached),
          do: {player.guid, hit.creature_id}

    actions =
      cond do
        caught == [] -> []
        state.caught? -> []
        true -> [{:public_event, :fail, @event, @lose_rule} | Enum.map(caught, &chained/1)]
      end

    {actions ++ [{:timer, :chain_sweep, data[:anchor_period_ms] || 2_000}],
     %{state | caught?: state.caught? or caught != [], sweeps: state.sweeps + 1}}
  end

  def on_timer(_name, _data, _ctx), do: :ok

  @impl true
  def on_public_event_finish(@event, _result, _ctx), do: [{:cancel_timer, :chain_sweep}]
  def on_public_event_finish(_event, _result, _ctx), do: :ok

  # The units that sweep the room, where they stand now (a chain bot patrols the store).
  defp chains(ctx, data) do
    for id <- [data[:chain_anchor], data[:chainbot]],
        is_integer(id),
        unit <- Context.creatures(ctx, id),
        do: unit
  end

  # The chain bots' rounds: each walks a square of `@round_radius` around where it stands, at
  # `@round_speed`, so a member has to watch them as well as the anchors (designed).
  defp rounds(ctx, data) do
    for unit <- chains(ctx, data),
        unit.creature_id == data[:chainbot],
        do: {:patrol, unit.guid, square(unit.position, @round_radius), [speed: @round_speed]}
  end

  defp square({x, y, z}, r),
    do: [{x + r, y, z}, {x, y, z + r}, {x - r, y, z}, {x, y, z - r}]

  # The first chain that reaches `position` (an anchor or a bot), or nil.
  defp hit_by(data, position, reached) do
    reach = data[:anchor_reach] || 3.5

    Enum.find(reached, fn unit -> distance(position, unit.position) <= reach end)
  end

  # The caught member carries the chained spell of what caught them (the client's own 77322 for an
  # anchor, 77324 for a bot).
  defp chained({guid, creature_id}) do
    data = WinterfestStations.station(:chain_store) || %{}

    spell =
      if creature_id == data[:chainbot],
        do: data[:chainbot_spell],
        else: data[:chain_anchor_spell]

    {:apply_aura, guid, spell}
  end

  defp distance({x1, y1, z1}, {x2, y2, z2}) do
    :math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2) + (z1 - z2) * (z1 - z2))
  end
end
