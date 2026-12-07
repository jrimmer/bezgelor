defmodule BezgelorWorld.Zone.HousingPlugs do
  @moduledoc """
  What a residence's plugs do while the zone runs (called from
  `Zone.HousingHooks` and `Zone.Harvest`; the pure rules are
  `BezgelorWorld.Housing.Plugs`, the payment `Housing.PlugPayment`).

  ## Harvest nodes

  A finished, undecayed mining, relic, thicket or garden plug has its
  HarvestUnit nodes in the zone (`sync/1` spawns and removes them as the plots
  change). They are ordinary harvest nodes (`Zone.Harvest`): the same
  tradeskill gate, yield, loot pinatas and XP, the same 3 to 5 minute respawn.
  The residence adds two rules, both through `Zone.Harvest`'s hooks:

    * who may harvest (`permit/3`): the owner, roommates and neighbours, never
      a plain visitor; the garden split "owner only" shuts neighbours out;
    * the neighbour split (`harvested/5`): a neighbour's yield is divided by the
      residence's harvest or garden split (`Housing.Plugs.owner_share/2`); the
      owner's part is mailed to the owner and the harvester is shown
      ServerHousingHarvestItemsSentToOwner (0x04FE).

  ## Decay

  A plug with upkeep (`Housing.Plugs.upkeep/1`) runs until its plot's
  `upkeep_expires_at`. A timer per plot fires then: the plug's nodes go and the
  client sees `upkeep_time` 0 (its Repair). Paying the upkeep cost (the plug
  update's Repair operation) starts a new period.

  The state lives under `state.housing` (`nodes`: plot index => `{plug id, generation}` whose
  nodes were spawned; `decays`: plot index => timer).
  """

  alias BezgelorData.Housing, as: Data
  alias BezgelorWorld.Housing.{Festival, Plugs, Residence}
  alias BezgelorWorld.Zone.Creatures

  require Logger

  # BuildState of a finished plug (4; see Housing.Rules).
  @build_complete BezgelorWorld.Housing.Rules.build_complete()
  # Process.send_after takes at most 2^32 ms (49 days); longer waits re-check daily.
  @max_wait_ms 86_400_000

  # -- sync -----------------------------------------------------------------------------

  @doc "The zone loaded its residence: spawn the nodes, arm the decay timers."
  @spec loaded(map()) :: map()
  def loaded(%{housing: %{residence: _}} = state), do: state |> start_upkeep() |> sync() |> arm_all()
  def loaded(state), do: state

  # A finished plug with upkeep that has no expiry yet (placed before upkeep
  # existed, or by the portal) starts its first period now.
  defp start_upkeep(%{housing: %{residence: r}} = state) do
    now = DateTime.utc_now()

    Enum.reduce(r.plots, state, fn
      {index, %{plug_item_id: plug, build_state: @build_complete, upkeep_expires_at: nil}}, st when plug > 0 ->
        case new_expiry(Data.plug(plug), now) do
          nil ->
            st

          at ->
            _ = safe_put(r.id, index, %{upkeep_expires_at: at})
            put_in(st.housing[:residence], Residence.put_plot(st.housing.residence, index, %{upkeep_expires_at: at}))
        end

      _, st ->
        st
    end)
  end

  defp safe_put(residence_id, index, attrs) do
    BezgelorDb.Housing.put_plot(residence_id, index, attrs)
  rescue
    _ -> :error
  end

  @doc "Plot `index` changed (a plug placed, finished, removed, repaired or decayed)."
  @spec plot_changed(map(), non_neg_integer()) :: map()
  def plot_changed(%{housing: %{residence: _}} = state, index), do: state |> sync() |> arm(index)
  def plot_changed(state, _index), do: state

  @doc """
  Bring the zone's nodes in line with the plots: nodes of plugs that are gone,
  decayed or changed are removed; a harvest plug with no nodes yet gets them.
  """
  @spec sync(map()) :: map()
  def sync(%{housing: %{residence: r}} = state) do
    now = DateTime.utc_now()
    wanted = wanted(r, now)
    have = Map.get(state.housing, :nodes, %{})

    removed = for {index, {plug, _gen}} <- have, Map.get(wanted, index) != plug, do: index
    kept = Map.drop(have, removed)
    added = for {index, plug} <- wanted, not Map.has_key?(kept, index), do: {index, plug}

    state = Enum.reduce(removed, state, &despawn(&2, &1))

    {state, spawned} =
      Enum.reduce(added, {state, %{}}, fn {index, plug}, {st, acc} ->
        # A generation per spawn: a respawn timer of an earlier plug on this plot finds another one.
        gen = System.unique_integer([:positive])
        {spawn_nodes(st, r, index, plug, gen), Map.put(acc, index, {plug, gen})}
      end)

    put_in(state.housing[:nodes], Map.merge(kept, spawned))
  end

  def sync(state), do: state

  # plot index => plug id of the plots that should have nodes now.
  defp wanted(r, now) do
    for {index, %{plug_item_id: plug, build_state: @build_complete} = plot} <- r.plots,
        Plugs.harvest(plug) != nil or Festival.supported?(r, index, plot),
        not decayed?(plot, now),
        into: %{},
        do: {index, plug}
  end

  @doc "Has the plot's plug run out of upkeep (a plug without upkeep never does)?"
  @spec decayed?(map(), DateTime.t()) :: boolean()
  def decayed?(%{plug_item_id: plug, upkeep_expires_at: %DateTime{} = at}, now) when plug > 0 do
    Plugs.upkeep(Data.plug(plug)) != nil and DateTime.compare(at, now) != :gt
  end

  def decayed?(_plot, _now), do: false

  defp spawn_nodes(state, r, index, plug, gen) do
    anchor = Plugs.anchor(r.property_info_id, index)

    {guids, creatures} =
      Enum.reduce(node_spawns(r, index, plug, gen, anchor), {[], state.zone_creatures}, fn spawn_def, {guids, cs} ->
        case Creatures.spawn_dynamic(cs, spawn_def) do
          {{:ok, guid}, cs} ->
            {[guid | guids], cs}

          {{:error, reason}, cs} ->
            Logger.warning("[Housing] unit #{spawn_def.creature_id} for plug #{plug} not spawned: #{inspect(reason)}")
            {guids, cs}
        end
      end)

    Logger.info("[Housing] plot #{index} of residence #{r.id}: #{length(guids)} units for plug #{plug}",
      residence_id: r.id
    )

    if Plugs.harvest(plug) do
      :telemetry.execute([:bezgelor, :housing, :harvest_nodes], %{count: length(guids)}, %{plug_item_id: plug, plot: index})
    end
    %{state | zone_creatures: creatures}
  end

  defp node_spawns(r, index, plug, gen, anchor) do
    spawns = Plugs.node_spawns(r.id, index, plug, anchor) ++ Festival.spawns(r, index, Map.fetch!(r.plots, index))

    for spawn_def <- spawns,
        do: put_in(spawn_def.housing[:gen], gen)
  end

  defp despawn(state, index) do
    rid = state.housing.residence.id

    guids =
      for %{spawn_def: %{housing: %{plot: ^index, residence_id: ^rid}}, entity: %{guid: guid}} <- Creatures.list(state.zone_creatures),
          do: guid

    creatures = Enum.reduce(guids, state.zone_creatures, &Creatures.remove(&2, &1))
    %{state | zone_creatures: creatures}
  end

  @doc "The harvest nodes the zone holds for a plot (their creature states)."
  @spec nodes(map(), non_neg_integer()) :: [map()]
  def nodes(state, index),
    do: for(%{spawn_def: %{housing: %{plot: ^index, residence_id: rid}}} = c <- Creatures.list(state.zone_creatures), rid == state.housing.residence.id, do: c)

  @doc "A gathered node comes back (the `{:harvest_respawn, spawn_def}` timer), unless its plug is gone or decayed."
  @spec respawn(map(), map()) :: map()
  def respawn(state, spawn_def) do
    %{zone_creatures: creatures} = do_respawn(as_residence(state, spawn_def), spawn_def)
    %{state | zone_creatures: creatures}
  end

  # The zone seen from the node's residence: a community's map holds its members'
  # residences too, each with its own plug units (`Zone.HousingHooks`, `member_plugs`).
  defp as_residence(%{housing: %{residence: %{id: main}} = h} = state, %{housing: %{residence_id: rid}})
       when rid != main do
    case Enum.find(Map.get(h, :members, []), &(&1.id == rid)) do
      nil -> state
      member -> %{state | housing: Map.merge(h, get_in(h, [Access.key(:member_plugs, %{}), rid]) || %{}) |> Map.put(:residence, member)}
    end
  end

  defp as_residence(state, _spawn_def), do: state

  defp do_respawn(state, %{housing: %{plot: index, plug_id: plug} = h} = spawn_def) do
    if get_in(state, [:housing, :nodes, index]) == {plug, Map.get(h, :gen)} do
      {_, creatures} = Creatures.spawn_dynamic(state.zone_creatures, spawn_def)
      %{state | zone_creatures: creatures}
    else
      state
    end
  end

  defp do_respawn(state, _spawn_def), do: state

  # -- who may harvest, and the split ---------------------------------------------------

  @doc """
  May player `guid` harvest a node of this residence? `:ok` for the owner,
  roommates and neighbours; `{:error, :not_neighbour}` for a visitor and
  `{:error, :owner_only}` for a neighbour at a garden set to owner only.
  """
  @spec permit(map(), non_neg_integer(), map()) :: :ok | {:error, atom()}
  def permit(state, guid, spawn_def), do: do_permit(as_residence(state, spawn_def), guid, spawn_def)

  defp do_permit(%{housing: %{residence: r}} = state, guid, %{housing: %{kind: kind}}) do
    case state.player_info[guid] do
      %{character: %{id: cid}} ->
        case Residence.relation(r, cid) do
          :owner ->
            :ok

          :visitor ->
            {:error, :not_neighbour}

          _ ->
            if kind == :garden and Plugs.owner_share(:garden, r.garden_sharing) == :forbidden,
              do: {:error, :owner_only},
              else: :ok
        end

      _ ->
        {:error, :not_here}
    end
  end

  defp do_permit(_state, _guid, _spawn_def), do: :ok

  @doc """
  The yield of a node of this residence, split for the harvester: the drops
  the harvester keeps. The owner's share (a neighbour's harvest only) is mailed
  to the owner and the harvester is told.
  """
  @spec harvested(map(), non_neg_integer(), map(), [map()]) :: [map()]
  def harvested(state, guid, spawn_def, drops), do: do_harvested(as_residence(state, spawn_def), guid, spawn_def, drops)

  defp do_harvested(%{housing: %{residence: r}} = state, guid, %{housing: %{kind: kind, plug_id: plug, plot: plot}}, drops) do
    with %{character: %{id: cid} = character, connection: connection} <- state.player_info[guid],
         true <- cid != r.owner_id,
         percent when is_integer(percent) and percent > 0 <- Plugs.owner_share(split_of(kind), split_value(r, kind)),
         {mine, [_ | _] = owner_items} <- Plugs.split(drops, percent) do
      send_to_owner(r, character, owner_items, plug, plot, percent, connection)
      mine
    else
      _ -> drops
    end
  end

  defp do_harvested(_state, _guid, _spawn_def, drops), do: drops

  defp split_of(:garden), do: :garden
  defp split_of(_), do: :harvest

  defp split_value(r, :garden), do: r.garden_sharing
  defp split_value(r, _), do: r.resource_sharing

  defp send_to_owner(r, character, owner_items, plug, plot, percent, connection) do
    names = Enum.map_join(owner_items, ", ", fn {item, n} -> "#{n} x #{item_name(item)}" end)

    result =
      BezgelorWorld.Mail.send_system(r.owner_id,
        sender: {:name, "Housing"},
        subject: "Harvest from your plot",
        message: "#{character.name} harvested on your plot and sent you your share: #{names}.",
        items: owner_items,
        source: "housing"
      )

    case result do
      {:ok, _mail} ->
        Logger.info("[Housing] #{character.name}'s harvest on plot #{plot} of residence #{r.id}: #{percent}% (#{names}) mailed to the owner",
          residence_id: r.id,
          character_id: character.id
        )

        :telemetry.execute([:bezgelor, :housing, :harvest_shared], %{count: length(owner_items)}, %{plug_item_id: plug, percent: percent})

        Bezgelor.Events.emit(:housing_harvest_shared, %{
          character_id: character.id,
          residence_id: r.id,
          owner_character_id: r.owner_id,
          participant_character_ids: [r.owner_id],
          plug_item_id: plug,
          plot: plot,
          percent: percent,
          items: Enum.map(owner_items, &Tuple.to_list/1)
        })

        packet = %BezgelorProtocol.Packets.World.Housing.ServerHousingHarvestItemsSentToOwner{items: owner_items}
        BezgelorProtocol.Connection.send_packet(connection, packet.__struct__.opcode(), encode(packet))

      {:error, reason} ->
        Logger.warning("[Housing] the owner's share of #{character.name}'s harvest couldn't be mailed: #{inspect(reason)}",
          residence_id: r.id
        )
    end
  end

  defp item_name(item_id), do: BezgelorWorld.Tradeskills.Admin.item_name(item_id)

  defp encode(%module{} = packet) do
    {:ok, writer} = module.write(packet, BezgelorProtocol.PacketWriter.new())
    BezgelorProtocol.PacketWriter.to_binary(writer)
  end

  # -- decay timers ---------------------------------------------------------------------

  defp arm_all(%{housing: %{residence: r}} = state),
    do: Enum.reduce(Map.keys(r.plots), state, &arm(&2, &1))

  # (Re)arm plot `index`'s decay timer for its plug's expiry.
  defp arm(%{housing: %{residence: r} = h} = state, index) do
    if ref = get_in(h, [Access.key(:decays, %{}), index]), do: Process.cancel_timer(ref)
    decays = Map.delete(Map.get(h, :decays, %{}), index)

    plot = r.plots[index]

    decays =
      case plot do
        %{plug_item_id: plug, build_state: @build_complete, upkeep_expires_at: %DateTime{} = at} when plug > 0 ->
          if Plugs.upkeep(Data.plug(plug)) do
            ms = DateTime.diff(at, DateTime.utc_now(), :millisecond)
            msg = {:housing, {:decay, r.id, index, plug}}
            Map.put(decays, index, Process.send_after(self(), msg, ms |> max(0) |> min(@max_wait_ms)))
          else
            decays
          end

        _ ->
          decays
      end

    put_in(state.housing[:decays], decays)
  end

  @doc """
  The decay timer of a plot fired: if the plug is still the same and has run
  out, its nodes go and the clients are sent the plots (`:decayed`, the caller
  broadcasts); a timer set for a longer wait re-arms itself. Returns
  `{:decayed | :waiting | :stale, state}`.
  """
  @spec decay_due(map(), non_neg_integer(), non_neg_integer()) :: {:decayed | :waiting | :stale, map()}
  def decay_due(%{housing: %{residence: r}} = state, index, plug) do
    case r.plots[index] do
      %{plug_item_id: ^plug} = plot ->
        if decayed?(plot, DateTime.utc_now()) do
          Logger.info("[Housing] the plug #{plug} on plot #{index} of residence #{r.id} ran out of upkeep", residence_id: r.id)
          {:decayed, state |> sync() |> arm(index)}
        else
          {:waiting, arm(state, index)}
        end

      _ ->
        {:stale, state}
    end
  end

  def decay_due(state, _index, _plug), do: {:stale, state}

  @doc "The expiry a plug placed (or repaired) now gets: now plus its upkeep period, nil without upkeep."
  @spec new_expiry(map() | nil, DateTime.t()) :: DateTime.t() | nil
  def new_expiry(nil, _now), do: nil

  def new_expiry(plug, now) do
    case Plugs.upkeep(plug) do
      %{seconds: seconds} -> DateTime.add(now, seconds, :second) |> DateTime.truncate(:second)
      nil -> nil
    end
  end
end
