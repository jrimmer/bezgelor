defmodule BezgelorWorld.Scripts.WarplotMatch do
  @moduledoc """
  A Warplot match (world 1610): the map script that runs `BezgelorWorld.Pvp.Warplot` with the data of
  `priv/data/instances/warplots.json` (the `pvp` block).

  What it does, in the order of a match:

    * **load**: the four generators (Creature2 36217 Red, 36214 Blue), at the rear of each base;
    * **initialized**: public event 253 starts; each team's Energy objective (1494 Red, 1495 Blue) is set to the
      full pool, each generator objective (1389 / 1390 Red, 1387 / 1388 Blue) to its generator's health, the
      Nano-Pak objectives (2441 Red, 2463 Blue) to 0;
    * **preparation** (everyone is in): each side's war party's plugs stand on its property (97 Red, 98 Blue) as
      their structure units (`BezgelorWorld.Warplots.Layout`);
    * **in progress**: every second the upkeep drains both teams' Energy, the living players near each Nano-Pak
      node capture it (objectives 1605-1609, owned by team 6 Red / 7 Blue), the owned nodes pay Nano-Paks and
      the generator objectives follow their generators' health, and each team is sent its plugs' state
      (ServerWarPlotPlugState). A player's death, a plug's and a generator's destruction drain its team's Energy;
    * each team's generators stand behind their forcefield (Creature2 68944 Red, 68945 Blue) and cannot be
      harmed until the enemy holds a node on its own side, the centre and a node on this team's side;
    * a team at 0 Energy, or without generators, loses; the match finishes (`{:match, :finish, ...}`) and the
      public event completes.

  The Warplots window (Warplots.lua) draws the two Energy bars and the four generators from these objectives.
  """
  use BezgelorWorld.Script, map: 1610

  @doc "The Warplot arena."
  def world_id, do: 1610

  alias BezgelorWorld.Pvp.{Warplot, WarplotRating}
  alias BezgelorProtocol.Packets.World.ServerWarPlotPlugState
  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Warplots.Layout

  @event 253
  # PublicResource2: the vital the Warplot abilities cost (the team's Nano-Paks).
  @nano_pak_vital 23
  # The Boss Summoner plug's structure unit (Creature2 45706).
  @boss_summoner 45_706
  # Plug repair: structure points per Nano-Pak (Spell4 43715 "1 Resource Per 20 Structure Points").
  @repair_points 20
  # A held Nano-Pak node regenerates its team's generators (the public record: "stacks per node"); the share of
  # their health per node and second is designed.
  @regen_per_node 0.002
  # War Coins at the end of a match (the 28 March 2014 patch notes, build 6600, the latest public figures): 180 to
  # each war party, 60 more to the winner.
  @war_coins_match 180
  @war_coins_win_bonus 60
  @tick_ms 1_000
  # PublicEventTeam of a match team: Red 0 -> 6, Blue 1 -> 7.
  @event_team %{0 => 6, 1 => 7}
  # The generators and the plugs' structure units stand still and never attack (they are targets, not fighters).
  @fixed %{stationary: true, passive: true}

  @impl true
  def on_load(_ctx) do
    c = config()

    actions =
      for g <- c["generators"] do
        {:spawn, g["creature_id"], List.to_tuple(g["position"]), tag: tag(g["team"], g["side"]), yaw: 0.0}
      end ++ for(g <- c["generators"], do: {:set_flags, {:spawned, tag(g["team"], g["side"])}, @fixed}) ++ spawn_doors(c)

    {actions, %{match: Warplot.new(node_ids(c)), done: false, plugs: %{}, open: %{0 => false, 1 => false}}}
  end

  @impl true
  def on_pvp_match_state(:initialized, ctx) do
    c = config()
    s = state(ctx)

    [{:public_event, :start, @event}] ++
      for team <- [0, 1] do
        {:public_event, :set, @event, {energy_obj(c, team), s.match.energy[team]}}
      end ++
      for team <- [0, 1], do: {:public_event, :set, @event, {paks_obj(c, team), 0}}
  end

  def on_pvp_match_state(:in_progress, ctx) do
    c = config()

    gens =
      for g <- c["generators"],
          guid <- Context.spawned(ctx, tag(g["team"], g["side"])),
          %{max_health: max} <- [Context.creature(ctx, guid)],
          do: {:public_event, :activate, @event, {generator_obj(c, g["team"], g["side"]), max || 1}}

    # Each team's generators start behind their forcefield: unharmed until the enemy opens the base.
    shields = Enum.flat_map([0, 1], &forcefield(c, &1, :up))

    # The spawn rooms' doors go down: the match is on.
    doors = for team <- ["red", "blue"], do: {:door, {:spawned, :"spawn_door_#{team}"}, :open}

    gens ++ shields ++ doors ++ [{:timer, :tick, @tick_ms}]
  end

  # Everyone is in: each side's war party's plugs stand on its property as their structure units.
  def on_pvp_match_state(:preparation, ctx) do
    s = state(ctx)

    plugs =
      for team <- [0, 1], st <- Layout.structures(war_party(ctx, team), team), into: %{} do
        {{team, st.index}, st}
      end

    spawns =
      Enum.flat_map(plugs, fn {{team, index}, st} ->
        t = plug_tag(team, index)
        [{:spawn, st.creature_id, st.position, tag: t, yaw: 0.0}, {:set_flags, {:spawned, t}, @fixed}]
      end)

    {spawns, %{s | plugs: plugs}}
  end

  def on_pvp_match_state(_state, _ctx), do: :ok

  @impl true
  def on_pvp_match_finish(winner, reason, ctx) do
    s = state(ctx)
    result = if winner == :draw or reason == :cancelled, do: :failure, else: :success
    {[{:cancel_timer, :tick}, {:public_event, :complete, @event, result}] ++ results(winner, reason, ctx, s),
     %{s | done: true}}
  end

  # The end: every player is sent both teams' results (ServerWarPartyMatchResults: rating, repair cost,
  # destroyed plugs, War Coins earned), each war party earns its War Coins and its team rating moves, and every
  # player's personal Warplot rating moves (`BezgelorWorld.Pvp.WarplotRating`). No repair bill (plug damage does not
  # persist since the 5 May 2015 update): 0.
  defp results(winner, reason, ctx, s) when reason != :cancelled do
    gids = Map.new([0, 1], &{&1, war_party(ctx, &1)})
    old = Map.new(gids, fn {team, gid} -> {team, team_rating(gid)} end)
    new = Map.new([0, 1], &{&1, WarplotRating.update(old[&1], old[1 - &1], WarplotRating.score(&1, winner))})

    entries =
      for team <- [0, 1] do
        destroyed = Enum.count(s.plugs, fn {{t, _}, st} -> t == team and st[:destroyed] end)
        [new[team], 0, destroyed, war_coins(team, winner)]
      end

    # The Manager is a separate process: the war parties' pools and ratings change there (casts, nothing waits).
    for team <- [0, 1], gid = gids[team], gid != nil do
      BezgelorWorld.Guild.Manager.add_war_coins(gid, war_coins(team, winner))
      BezgelorWorld.Guild.Manager.record_warplot(gid, WarplotRating.score(team, winner), new[team])
    end

    # The personal ratings are database rows: written off the zone's process.
    teams = ctx |> Context.players() |> Enum.group_by(& &1.team, & &1.character_id) |> Map.take([0, 1])
    Task.start(fn -> WarplotRating.record_players(Map.merge(%{0 => [], 1 => []}, teams), winner) end)

    [{:packet, :players, %BezgelorProtocol.Packets.World.ServerWarPartyMatchResults{entries: entries}}]
  end

  defp results(_winner, _reason, _ctx, _s), do: []

  # A war party's team rating (its guild view), the starting rating when it has none yet (or no war party).
  defp team_rating(nil), do: WarplotRating.start()

  defp team_rating(gid) do
    case BezgelorWorld.Guild.Manager.guild(gid) do
      %{rating: r} when is_integer(r) and r > 0 -> r
      _ -> WarplotRating.start()
    end
  end

  # War Coins for taking part: both war parties, the winner's bonus on top (a draw pays no bonus).
  defp war_coins(team, team), do: @war_coins_match + @war_coins_win_bonus
  defp war_coins(_team, _winner), do: @war_coins_match

  @impl true
  def on_timer(:tick, _data, ctx) do
    s = state(ctx)

    if s.done do
      :ok
    else
      c = config()
      {match, events} = Warplot.tick(s.match, presence(ctx, c))
      {open, shields} = bases(c, s.open, match)
      s = %{s | open: open}

      {translate(events, c) ++ shields ++ regen(ctx, c, match) ++ generator_health(ctx, c) ++ plug_state(ctx, s) ++
         nano_pak_vitals(ctx, match) ++ finish(match) ++
         [{:timer, :tick, @tick_ms}],
       %{s | match: match, done: match.winner != nil}}
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  # A player's death drains its team's Energy; a generator's destruction counts against its team.
  @impl true
  def on_unit_death(%{type: :player} = unit, _killer, ctx) do
    s = state(ctx)

    case Context.player(ctx, unit.guid) do
      %{team: team} when team in [0, 1] and not s.done -> apply_events(s, Warplot.death(s.match, team))
      _ -> :ok
    end
  end

  def on_unit_death(%{creature_id: cid} = unit, _killer, ctx) when cid in [36214, 36217] do
    s = state(ctx)
    c = config()

    case Enum.find(c["generators"], &(unit.guid in Context.spawned(ctx, tag(&1["team"], &1["side"])))) do
      %{"team" => team, "side" => side} when not s.done ->
        apply_events(s, Warplot.generator_destroyed(s.match, team, String.to_existing_atom(side)))

      _ ->
        :ok
    end
  end

  # A plug's structure unit destroyed drains its team's Energy.
  def on_unit_death(%{type: :creature} = unit, _killer, ctx) do
    s = state(ctx)

    case Enum.find(s.plugs, fn {{team, index}, _} -> unit.guid in Context.spawned(ctx, plug_tag(team, index)) end) do
      {{team, _index} = key, _} when not s.done ->
        {actions, s} = apply_events(s, Warplot.plug_destroyed(s.match, team))
        {actions, %{s | plugs: Map.update!(s.plugs, key, &Map.put(&1, :destroyed, true))}}

      _ ->
        :ok
    end
  end

  def on_unit_death(_unit, _killer, _ctx), do: :ok

  # The Upgrade ability (Spell4 43718, BezgelorWorld.Scripts.WarplotPlugUpgrade) on one of the team's plugs: the
  # next tier's structure unit takes its place for the tier's HousingWarplotPlugInfo upgradeCost in Nano-Paks.
  @impl true
  def on_signal(:plug_upgrade, %{player: player, unit: unit}, ctx) do
    s = state(ctx)
    c = config()

    with false <- s.done,
         %{team: team} when team in [0, 1] <- Context.player(ctx, player),
         {{^team, index} = key, st} <-
           Enum.find(s.plugs, fn {{t, i}, _} -> unit in Context.spawned(ctx, plug_tag(t, i)) end),
         tier = Map.get(st, :tier, 0),
         true <- tier < 2 and not Map.get(st, :destroyed, false),
         cost when is_integer(cost) <- upgrade_cost(st.plug_item_id, tier + 1),
         {:ok, match} <- Warplot.spend(s.match, team, cost) do
      t = plug_tag(team, index)
      next = Enum.at(st.tiers, tier + 1)

      {[
         {:despawn, {:spawned, t}},
         {:spawn, next, st.position, tag: t, yaw: 0.0},
         {:set_flags, {:spawned, t}, @fixed},
         {:public_event, :set, @event, {paks_obj(c, team), match.paks[team]}}
       ], %{s | match: match, plugs: Map.put(s.plugs, key, st |> Map.put(:tier, tier + 1) |> Map.put(:creature_id, next))}}
    else
      _ -> :ok
    end
  end

  # The Repair ability (Spell4 43715, BezgelorWorld.Scripts.WarplotPlugRepair) on one of the team's plugs: the
  # structure gets back what the team's Nano-Paks pay for, one Nano-Pak per 20 points (the spell's own rate).
  def on_signal(:plug_repair, %{player: player, unit: unit}, ctx) do
    s = state(ctx)
    c = config()

    with false <- s.done,
         %{team: team} when team in [0, 1] <- Context.player(ctx, player),
         {{^team, _index}, st} <-
           Enum.find(s.plugs, fn {{t, i}, _} -> unit in Context.spawned(ctx, plug_tag(t, i)) end),
         false <- Map.get(st, :destroyed, false),
         %{health: hp, max_health: max, alive?: true} when max > hp <- Context.creature(ctx, unit),
         paks = min(div(max - hp + @repair_points - 1, @repair_points), s.match.paks[team]),
         true <- paks > 0,
         {:ok, match} <- Warplot.spend(s.match, team, paks) do
      {[
         {:set_health, unit, min(hp + paks * @repair_points, max)},
         {:public_event, :set, @event, {paks_obj(c, team), match.paks[team]}}
       ], %{s | match: match}}
    else
      _ -> :ok
    end
  end

  # A boss token (ClientCastGuildBossToken, through Zone.Instance.map_signal/3): the team needs its Boss Summoner
  # plug standing, at least at the token's HousingWarplotBossToken minimumUpgradeTierEnum; one token leaves the
  # war party's vault and the player casts its summon.
  def on_signal(:boss_token, %{player: player, guild: gid, item_id: item_id} = data, ctx) do
    s = state(ctx)

    with false <- s.done,
         %{team: team} when team in [0, 1] <- Context.player(ctx, player),
         %{minimumUpgradeTierEnum: min_tier} <- BezgelorWorld.Guild.BossTokens.token(item_id),
         true <-
           Enum.any?(s.plugs, fn {{t, _}, st} ->
             t == team and @boss_summoner in st.tiers and not Map.get(st, :destroyed, false) and Map.get(st, :tier, 0) >= min_tier
           end),
         {:ok, spell4_id} <- BezgelorWorld.Guild.BossTokens.take(gid, item_id) do
      # The zone's own process: a cast, handled after this hook.
      BezgelorWorld.Zone.Instance.cast_spell(Context.zone(ctx), player, %{spell4_id: spell4_id, client_cast_id: Map.get(data, :cast_id, 0)})
      [{:log, :info, "Warplot: team #{team} summons with boss token #{item_id}"}]
    else
      _ -> :ok
    end
  end

  # A plug ability was cast (BezgelorWorld.Scripts.WarplotPlugAbilities): its Nano-Paks (its Spell4 cost in
  # vital 23) come out of the team's pool; never below 0.
  def on_signal(:ability_cost, %{player: player, spell4_id: spell4_id}, ctx) do
    s = state(ctx)
    c = config()

    with false <- s.done,
         %{team: team} when team in [0, 1] <- Context.player(ctx, player),
         cost when cost > 0 <-
           BezgelorWorld.Spell.Vital.costs(spell4_id) |> Enum.filter(&(&1.vital == @nano_pak_vital)) |> Enum.map(& &1.amount) |> Enum.sum() do
      paks = max(s.match.paks[team] - round(cost), 0)
      match = put_in(s.match.paks[team], paks)
      {[{:public_event, :set, @event, {paks_obj(c, team), paks}}], %{s | match: match}}
    else
      _ -> :ok
    end
  end

  def on_signal(_name, _data, _ctx), do: :ok

  # HousingWarplotPlugInfo.upgradeCost01 (tier 0 -> 1) and upgradeCost02 (1 -> 2) of the plug.
  defp upgrade_cost(plug_item_id, to_tier) do
    case Enum.find(BezgelorData.Store.list(:housing_warplot_plug_info), &(&1.housingPlugItemId == plug_item_id)) do
      %{} = row -> Map.get(row, :"upgradeCost0#{to_tier}")
      nil -> nil
    end
  end


  # Each team is sent its own plugs' state (ServerWarPlotPlugState: the WarpartyBattle window's plug list).
  defp plug_state(ctx, s) do
    for team <- [0, 1],
        guids = for(p <- Context.players(ctx), p.team == team, do: p.guid),
        guids != [] do
      plugs =
        for {{^team, index}, st} <- s.plugs do
          {hp, max} =
            case Enum.map(Context.spawned(ctx, plug_tag(team, index)), &Context.creature(ctx, &1)) do
              [%{health: hp, max_health: max} | _] -> {hp || 0, max || 0}
              _ -> {0, 0}
            end

          %{index: index, health: if(st[:destroyed], do: 0, else: hp), max_health: max, tier: Map.get(st, :tier, 0)}
        end

      {:packet, guids, %ServerWarPlotPlugState{plugs: plugs}}
    end
  end

  # The war party most of a team's players belong to.
  defp war_party(ctx, team) do
    ctx
    |> Context.players()
    |> Enum.filter(&(&1.team == team))
    |> Enum.map(&(BezgelorWorld.Housing.Warplot.war_party_of(&1.character_id) |> then(fn g -> g && g.id end)))
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
    |> Enum.max_by(fn {_gid, n} -> n end, fn -> {nil, 0} end)
    |> elem(0)
  end

  defp plug_tag(team, index), do: :"plug_#{team}_#{index}"

  # -- helpers -------------------------------------------------------------------------------

  defp apply_events(s, {match, events}) do
    c = config()
    {translate(events, c) ++ finish(match), %{s | match: match, done: match.winner != nil}}
  end

  defp finish(%Warplot{winner: nil}), do: []
  defp finish(%Warplot{winner: winner}), do: [{:match, :finish, {:pvp, winner, :completed}}]

  defp translate(events, c) do
    Enum.flat_map(events, fn
      {:energy, team, left} -> [{:public_event, :set, @event, {energy_obj(c, team), left}}]
      {:paks, team, paks} -> [{:public_event, :set, @event, {paks_obj(c, team), paks}}]
      {:node_captured, obj, team} -> [{:public_event, :owner, @event, {obj, @event_team[team]}}]
      {:generator_destroyed, team, side} -> [{:public_event, :set, @event, {generator_obj(c, team, to_string(side)), 0}}]
      {:won, team, why} -> [{:log, :info, "Warplot: #{inspect(team)} wins (#{why})"}]
      _ -> []
    end)
  end

  # The Warplot abilities cost PublicResource2 (vital 23: Repair 43715 costs 60): every player carries the team's
  # Nano-Paks there, so the casts pass their cost check; the pool itself is the match's.
  defp nano_pak_vitals(ctx, match) do
    for team <- [0, 1],
        guids = for(p <- Context.players(ctx), p.team == team, do: p.guid),
        guids != [],
        do: {:set_vital, guids, @nano_pak_vital, match.paks[team]}
  end

  # Each spawn room's two doors (Creature2 55037 standing for the map's PRP_PvP_Warplots_Door_000 props), shut until
  # the match starts.
  defp spawn_doors(c) do
    d = c["spawn_doors"]

    for team <- ["red", "blue"], door <- d[team] do
      {:spawn, d["creature_id"], List.to_tuple(door["position"]),
       tag: :"spawn_door_#{team}", door: true, active_prop_id: door["active_prop_id"]}
    end
  end

  # A team's base opens (its forcefield falls, its generators can be harmed) while the enemy holds a node on its
  # own side, the centre and a node on this team's side (Warplot.base_open?/3); it closes again when that stops.
  defp bases(c, open, match) do
    sides = Map.new(c["nano_pak_nodes"], &{&1["objective_id"], side(&1["side"])})

    Enum.reduce([0, 1], {open, []}, fn team, {open, actions} ->
      now? = Warplot.base_open?(match, team, sides)

      cond do
        now? == open[team] -> {open, actions}
        now? -> {Map.put(open, team, true), actions ++ forcefield(c, team, :down)}
        true -> {Map.put(open, team, false), actions ++ forcefield(c, team, :up)}
      end
    end)
  end

  defp side("center"), do: :center
  defp side(team), do: team

  # The team's forcefields on its generators (Creature2 68944 Red, 68945 Blue), and the generators' protection.
  defp forcefield(c, team, up_or_down) do
    creature = c["forcefields"][if(team == 0, do: "red", else: "blue")]

    for g <- c["generators"], g["team"] == team, reduce: [] do
      acc ->
        t = :"forcefield_#{team}_#{g["side"]}"
        gen = {:spawned, tag(team, g["side"])}

        acc ++
          case up_or_down do
            :up ->
              [
                {:spawn, creature, List.to_tuple(g["position"]), tag: t, yaw: 0.0},
                {:set_flags, {:spawned, t}, Map.put(@fixed, :invulnerable, true)},
                {:set_flags, gen, %{invulnerable: true}}
              ]

            :down ->
              [{:despawn, {:spawned, t}}, {:set_flags, gen, %{invulnerable: false}}]
          end
    end
  end

  # Each node a team holds heals its living generators a share of their health every second.
  defp regen(ctx, c, match) do
    for team <- [0, 1],
        held = Enum.count(match.nodes, fn {_id, n} -> n.owner == team end),
        held > 0,
        g <- c["generators"],
        g["team"] == team,
        guid <- Context.spawned(ctx, tag(g["team"], g["side"])),
        %{health: hp, max_health: max, alive?: true} when hp < max <- [Context.creature(ctx, guid)],
        do: {:set_health, guid, min(hp + max(round(max * @regen_per_node * held), 1), max)}
  end

  # The generator objectives follow their generators' health (the window draws them).
  defp generator_health(ctx, c) do
    for g <- c["generators"],
        guid <- Context.spawned(ctx, tag(g["team"], g["side"])),
        %{health: hp, alive?: true} <- [Context.creature(ctx, guid)],
        do: {:public_event, :set, @event, {generator_obj(c, g["team"], g["side"]), hp}}
  end

  # The living players of each team within a node's radius: %{objective_id => %{team => count}}.
  defp presence(ctx, c) do
    radius = get_in(c, ["node_radius", "value"]) || 15.0
    players = for p <- Context.players(ctx), p.alive?, p.team in [0, 1], do: p

    Map.new(c["nano_pak_nodes"], fn n ->
      pos = List.to_tuple(n["position"])
      near = Enum.filter(players, &(Context.distance(&1.position, pos) <= radius))
      {n["objective_id"], Enum.frequencies_by(near, & &1.team)}
    end)
  end

  defp node_ids(c), do: for(n <- c["nano_pak_nodes"], do: n["objective_id"])

  defp energy_obj(c, 0), do: c["energy_objectives"]["red"]
  defp energy_obj(c, 1), do: c["energy_objectives"]["blue"]
  defp paks_obj(c, 0), do: c["nano_pak_objectives"]["red"]
  defp paks_obj(c, 1), do: c["nano_pak_objectives"]["blue"]
  defp generator_obj(c, team, side), do: c["generator_objectives"]["#{if team == 0, do: "red", else: "blue"}_#{side}"]

  defp tag(team, side), do: :"generator_#{team}_#{side}"

  defp config do
    case BezgelorData.Instances.get("warplots") do
      %{"pvp" => pvp} -> pvp
      _ -> raise "warplots instance data missing"
    end
  end
end
