defmodule BezgelorWorld.Tutorial.Arkship do
  @moduledoc """
  The original arkship tutorials (the Gambler's Ruin, world 1537) as data and
  pure rules, the counterpart of `BezgelorWorld.Tutorial` for the New Player
  Experience. The spec is the `tutorial` block (variant `arkship`) of the
  world's instance data (`exile-arkship.json`, `tools/research/npe/gen_arkship.py`);
  docs/dungeons/exile-arkship.md has the research.

  The chain is ordinary quests with givers and receivers. What the server adds:

    * **The tram and the teleporters**: no Spell4 Teleport effect points into
      the map, and the client sends nothing on a pad, so when a "Ride the tram"
      / "Take the teleporter" EnterArea objective completes the player is moved
      to the next deck (`objective_teleports`).
    * **The Cryo Awakening Protocol's end**: completing it wakes the character
      in the Cryogenics Bay (`quest_teleports`).
    * **The departure**: a Departures Terminal (its yes/no client-side
      interaction answered) takes the player to the chosen zone once Rhoda's
      briefing is done.
    * **Prompts**: the tutorial popups and flag-1 communicator calls of the
      steps (`prompts`).

  Every function returns script actions, like `BezgelorWorld.Tutorial`.
  """

  alias BezgelorWorld.Quest.Info

  @accepted 1
  @achieved 2
  @completed 3
  @use_range 15.0

  @doc false
  def parse(t, doc) do
    %{
      variant: "arkship",
      world_id: doc["world_id"],
      faction: t["faction"],
      quest_teleports:
        for q <- t["quest_teleports"] || [] do
          %{quest: q["quest"], state: state_code(q["state"]), to: q["to"]}
        end,
      objective_teleports: Map.new(t["objective_teleports"] || [], &{&1["objective"], &1["to"]}),
      escorts: for(e <- t["escorts"] || [], do: %{quest: e["quest"], rescue: e["rescue"], deliver: e["deliver"]}),
      voyage: t["voyage"],
      departures:
        for d <- t["departures"] || [] do
          %{creature_id: d["creature_id"], destination: d["destination"], objective_id: d["objective_id"], also: d["also"] || []}
        end,
      locations: Map.new(t["locations"] || %{}, fn {k, l} -> {k, location(l)} end),
      destinations: Map.new(t["destinations"] || %{}, fn {k, l} -> {k, location(l)} end),
      prompts:
        for p <- t["prompts"] || [] do
          %{
            on: String.to_atom(p["on"]),
            quest: p["quest"],
            index: p["index"],
            tutorials: p["tutorials"] || [],
            communicator: p["communicator"]
          }
        end,
      protocol: protocol(t["protocol"]),
      defenses:
        for d <- t["defenses"] || [] do
          %{after: d["after"], objective: d["objective"], wl: d["wl"], radius: d["radius"] || 10.0, waves: d["waves"] || []}
        end,
      on_death: Map.new(t["on_death"] || [], &{&1["creature_id"], &1["spawn"]}),
      quest_ids: arkship_quests(doc)
    }
  end

  defp protocol(nil), do: nil

  defp protocol(p) do
    lines = fn list -> for [id, ms] <- list || [], do: {id, ms} end

    %{
      quest: p["quest"],
      guide: p["guide"],
      barrier: p["barrier"],
      hint: p["hint"],
      range: p["voice_range"] || 200.0,
      arrival: lines.(p["arrival"]),
      steps:
        for s <- p["steps"] || [] do
          %{wl: s["wl"], radius: s["radius"], lines: lines.(s["lines"]), opens: s["opens"], shows: s["shows"] || []}
        end,
      quest_lines: Map.new(p["quest_lines"] || %{}, fn {k, v} -> {state_code(k), lines.(v)} end),
      completed_opens: p["completed_opens"],
      exit: %{wl: p["exit"]["wl"], radius: p["exit"]["radius"], lines: lines.(p["exit"]["lines"]), to: p["exit"]["to"]},
      barriers: for([x, y, z] <- p["barriers"] || [], do: {x / 1, y / 1, z / 1})
    }
  end

  defp state_code("completed"), do: @completed
  defp state_code("achieved"), do: @achieved
  defp state_code(_), do: @accepted

  defp location(%{"position" => [x, y, z]} = l),
    do: %{
      world_id: l["world_id"],
      zone_id: l["zone_id"] || 0,
      position: {x / 1, y / 1, z / 1},
      rotation: {(l["yaw"] || 0) * :math.pi() / 180, 0.0, 0.0},
      label: l["label"]
    }

  # The quests of the map: the teleports' and the voyage.
  defp arkship_quests(doc) do
    t = doc["tutorial"] || %{}
    Enum.uniq([t["voyage"] | for(q <- t["quest_teleports"] || [], do: q["quest"])]) |> Enum.reject(&is_nil/1)
  end

  @doc "The player entered the map: the first visit's prompts (spawns come with the instance)."
  def arrival(spec, player, quests, spawned?) do
    first =
      if Enum.all?(spec.quest_ids, &(quests.(&1) == nil)),
        do: story_intro(spec, player) ++ prompts(spec, player, :arrival),
        else: []

    wait = if first != [], do: arrival_length(spec), else: 0
    first ++ protocol_arrival(spec.protocol, player, quests, spawned?, wait)
  end

  # -- the Cryo Awakening Protocol --------------------------------------------------------------------------
  # Its quest has one objective (the Holobots); the other steps are places on the corridor, said by the guide
  # (Noelia) and held by the barriers. Progress (`steps` done, per player) lives in the map script.

  # Barriers still closed for the quest's state, and the welcome on a first visit.
  defp protocol_arrival(nil, _player, _quests, _spawned?, _wait), do: []

  # `wait`: the arrival cinematic's length; the guide's welcome starts when it ends.
  defp protocol_arrival(p, player, quests, spawned?, wait) do
    state = state(quests, p.quest)

    closed =
      cond do
        state == @completed -> []
        state in [@accepted, @achieved] -> [p.completed_opens]
        true -> Enum.to_list(0..(length(p.barriers) - 1))
      end

    barriers =
      if spawned?,
        do: [],
        else: for(i <- closed, do: {:spawn, p.barrier, Enum.at(p.barriers, i), %{tag: {:protocol_barrier, i}, yaw: 0.0}})

    hints =
      if spawned? or state != nil or is_nil(p.hint),
        do: [],
        else: for({step, i} <- Enum.with_index(p.steps), at <- [anchor(step.wl)], at != nil, do: {:spawn, p.hint, at, %{tag: {:protocol_hint, i}}})

    barriers ++ hints ++ if(state == nil, do: say(p, player, p.arrival, wait), else: [])
  end

  @doc """
  A tick of the protocol for one player: `{actions, done}`. `done` counts the places reached (the steps); the quest's
  hand-in sets it to steps + 1 (the map script, on `{:protocol_completed, guid}`); the exit then sets steps + 2.
  """
  def protocol_tick(%{protocol: nil}, _player, _quests, done), do: {[], done}

  def protocol_tick(%{protocol: p} = spec, player, quests, done) do
    steps = length(p.steps)
    state = state(quests, p.quest)

    cond do
      done < steps and state == nil ->
        step = Enum.at(p.steps, done)

        if at?(player, step.wl, step.radius),
          do: {say(p, player, step.lines) ++ open(step.opens) ++ reached(p, step, done), done + 1},
          else: {[], done}

      # The quest handed in leaves the quest list (its state reads nil): every step passed and the quest no longer
      # in progress means the last barrier (opened at the hand-in) has been crossed.
      done == steps + 1 and at?(player, p.exit.wl, max(p.exit.radius, 10.0)) ->
        exit_ms = p.exit.lines |> Enum.map(&elem(&1, 1)) |> Enum.sum()
        drop = teleport(spec, player, p.exit.to) ++ cinematic_after_exit(spec, player)
        {say(p, player, p.exit.lines) ++ [{:timer, {:later, player.guid, :protocol_exit}, exit_ms, drop}], steps + 2}

      true ->
        {[], done}
    end
  end

  defp cinematic_after_exit(spec, player) do
    case cinematic(spec, :protocol_exit) do
      nil -> []
      module -> [{:cinematic_on_arrival, player.guid, module}]
    end
  end

  # The guide's lines one after the other: the first now, each next one when the previous has been said.
  defp say(p, player, lines, start \\ 0) do
    {actions, _} =
      Enum.map_reduce(lines, start, fn {id, ms}, at ->
        speak = {:speak, {:creature_id, p.guide}, id, p.range}
        action = if at == 0, do: speak, else: {:timer, {:later, player.guid, id}, at, [speak]}
        {action, at + ms}
      end)

    actions
  end

  # A step reached: its hint arrow goes, what it shows appears over its anchor (the Nexus hologram over the display).
  defp reached(p, step, i) do
    shown =
      case anchor(step.wl) do
        {x, y, z} -> for id <- step.shows, do: {:spawn, id, {x, y + 3.0, z}, %{tag: {:protocol_shown, i}}}
        nil -> []
      end

    if(p.hint, do: [{:despawn, {:spawned, {:protocol_hint, i}}}], else: []) ++ shown
  end

  defp anchor(wl_id) do
    case BezgelorData.get_world_location(wl_id) do
      {:ok, wl} -> {wl.position0 / 1, wl.position1 / 1, wl.position2 / 1}
      _ -> nil
    end
  end

  defp open(nil), do: []
  defp open(i), do: [{:despawn, {:spawned, {:protocol_barrier, i}}}]

  defp protocol_quest(nil, _player, _quest_id, _new), do: []

  defp protocol_quest(%{quest: quest_id} = p, player, quest_id, new) do
    # The hand-in also marks the protocol done for the player (`{:protocol_completed, guid}`, kept by the map
    # script): the exit then works whatever steps were passed before the quest was taken.
    opens = if new == @completed, do: open(p.completed_opens) ++ [{:protocol_completed, player.guid}], else: []
    say(p, player, Map.get(p.quest_lines, new, [])) ++ opens
  end

  defp protocol_quest(_p, _player, _quest_id, _new), do: []

  defp at?(%{position: {x, y, z}}, wl_id, radius) do
    case BezgelorData.get_world_location(wl_id) do
      {:ok, wl} -> :math.sqrt((x - wl.position0) ** 2 + (y - wl.position1) ** 2 + (z - wl.position2) ** 2) <= radius
      _ -> false
    end
  end

  defp at?(_player, _wl_id, _radius), do: false

  # The cinematics built from their scene actors (`BezgelorWorld.Cinematic.ArkshipScene`), by world and moment:
  # `:arrival` on the first visit, `:protocol_exit` and `{:arrive, objective}` play once the teleport has landed, `{:objective, objective}` at
  # once, `{:objective_then, objective}` => `{module, next}` plays and completes `next` when it ends. The departure plays
  # the recorded scenes (`@departure_scenes`).
  @cinematics %{
    1537 => %{
      :arrival => BezgelorWorld.Cinematic.ArkshipExileDruseraCryo,
      :protocol_exit => BezgelorWorld.Cinematic.ArkshipExileCryo,
      {:objective, 15_736} => BezgelorWorld.Cinematic.ArkshipExileSadie,
      {:arrive, 15_728} => BezgelorWorld.Cinematic.ArkshipExileTram,
      {:arrive, 15_743} => BezgelorWorld.Cinematic.ArkshipExileBridge
    },
    1634 => %{
      :arrival => BezgelorWorld.Cinematic.ArkshipDominionDruseraCryo,
      :protocol_exit => BezgelorWorld.Cinematic.ArkshipDominionCryo,
      {:objective, 12_875} => BezgelorWorld.Cinematic.ArkshipDominionSuspiciousCitizen,
      {:objective, 19_154} => BezgelorWorld.Cinematic.ArkshipDominionInterrogation,
      {:arrive, 16_148} => BezgelorWorld.Cinematic.ArkshipDominionTram,
      # entering the Imperial Sanctorium plays the Sanctum; its end completes the "CINEMATIC" objective 19188
      {:objective_then, 19_187} => {BezgelorWorld.Cinematic.ArkshipDominionSanctum, 19_188}
    }
  }

  defp cinematic(spec, moment), do: get_in(@cinematics, [spec.world_id, moment])

  defp arrival_length(spec) do
    case cinematic(spec, :arrival) do
      nil -> 0
      module -> if function_exported?(module, :duration, 0), do: module.duration(), else: 0
    end
  end

  # The arrival cinematic on the first visit (no quest of the map taken yet).
  defp story_intro(spec, player) do
    case cinematic(spec, :arrival) do
      nil -> []
      module -> [{:cinematic, player.guid, module}]
    end
  end

  @doc "A quest changed state."
  def quest_changed(spec, player, quest_id, new, _quests) do
    teleports =
      for %{quest: ^quest_id, state: ^new, to: to} <- spec.quest_teleports, action <- teleport(spec, player, to), do: action

    scene =
      case cinematic(spec, {:quest, quest_id, new}) do
        nil -> []
        module -> [{:cinematic_on_arrival, player.guid, module}]
      end

    accepted = if new == @accepted, do: prompts(spec, player, {:accepted, quest_id}), else: []
    teleports ++ scene ++ accepted ++ protocol_quest(spec.protocol, player, quest_id, new)
  end

  @doc "An objective progressed: a finished tram/teleporter step moves the player."
  def objective_changed(spec, player, quest_id, index, quests, _construct?) do
    if objective_done?(quests, quest_id, index) do
      objective_id =
        with {:ok, info} <- Info.get(quest_id), %{id: id} <- Enum.at(info.objectives, index), do: id, else: (_ -> nil)

      teleport =
        case Map.get(spec.objective_teleports, objective_id) do
          to when is_binary(to) -> teleport(spec, player, to)
          _ -> []
        end

      scenes =
        for {moment, kind} <- [{{:objective, objective_id}, :cinematic}, {{:arrive, objective_id}, :cinematic_on_arrival}],
            module <- [cinematic(spec, moment)],
            module != nil,
            do: {kind, player.guid, module}

      defense = for d <- spec.defenses, d.after == objective_id, do: {:tutorial_defense, player.guid, d}

      then =
        case cinematic(spec, {:objective_then, objective_id}) do
          {module, next} -> [{:cinematic, player.guid, module}, {:timer, {:later, player.guid, next}, module.duration(), [{:advance_objective, player.guid, next, 1}]}]
          nil -> []
        end

      teleport ++ scenes ++ then ++ defense ++ prompts(spec, player, {:objective, quest_id, index})
    else
      escort(spec, player, quest_id, index, quests)
    end
  end

  # An escort objective's delivery (a planter reached) takes every rescued
  # follower along: the delivery count catches up with the rescue count.
  defp escort(spec, player, quest_id, index, quests) do
    with %{rescue: rescued, deliver: deliver} <- Enum.find(spec.escorts, &(&1.quest == quest_id)),
         {:ok, info} <- Info.get(quest_id),
         ^index <- Enum.find_index(info.objectives, &(&1.id == deliver)),
         rescue_index when is_integer(rescue_index) <- Enum.find_index(info.objectives, &(&1.id == rescued)),
         {_state, progress} <- quests.(quest_id) do
      missing = Enum.at(progress, rescue_index, 0) - Enum.at(progress, index, 0)
      if missing > 0, do: [{:advance_objective, player.guid, deliver, missing}], else: []
    else
      _ -> []
    end
  end

  @doc """
  The waves of a defense (`spec.defenses`), wave `n` around its anchor: spawn actions tagged
  `{:tutorial_defense, objective, n}`.
  """
  def defense_wave(%{wl: wl, radius: r, waves: waves, objective: objective}, n) do
    with ids when is_list(ids) <- Enum.at(waves, n),
         {:ok, w} <- BezgelorData.get_world_location(wl) do
      count = length(ids)

      for {id, i} <- Enum.with_index(ids) do
        a = 2 * :math.pi() * i / max(count, 1)
        at = {w.position0 + r * :math.cos(a), w.position1, w.position2 + r * :math.sin(a)}
        {:spawn, id, at, %{tag: {:tutorial_defense, objective, n}}}
      end
    else
      _ -> []
    end
  end

  @doc "What a creature's death leaves (`spec.on_death`): the unit to spawn where it fell."
  def on_death(spec, %{creature_id: id, position: at}) do
    case Map.get(spec.on_death, id) do
      nil -> []
      spawn -> [{:spawn, spawn, at, %{}}]
    end
  end

  def on_death(_spec, _unit), do: []

  @doc "A unit used: the Departures Terminals."
  def activated(spec, player, unit, _kind, quests) do
    with %{} = d <- Enum.find(spec.departures, &(&1.creature_id == unit.creature_id)),
         true <- near?(player, unit) do
      voyage = spec.voyage

      if state(quests, voyage) in [@accepted, @achieved] and objective_done?(quests, voyage, 0) do
        for(o <- [d.objective_id | d.also], do: {:advance_objective, player.guid, o, 1}) ++ depart(spec, player, d.destination)
      else
        [{:log, :info, "[Tutorial] departure #{d.creature_id} refused: briefing not done"}]
      end
    else
      _ -> []
    end
  end

  @doc "The prompts for `:arrival`, `{:accepted, quest}`, `{:objective, quest, index}`."
  def prompts(spec, player, event) do
    for p <- spec.prompts, matches?(p, event), action <- prompt_actions(p, player), do: action
  end

  defp matches?(%{on: :arrival}, :arrival), do: true
  defp matches?(%{on: :accepted, quest: q}, {:accepted, q}), do: true
  defp matches?(%{on: :objective, quest: q, index: i}, {:objective, q, i}), do: true
  defp matches?(_, _), do: false

  defp prompt_actions(p, player) do
    tutorials = for id <- p.tutorials, do: {:tutorial, player.guid, id}

    calls =
      if p.communicator,
        do: [{:packet, player.guid, %BezgelorProtocol.Packets.World.ServerCommunicatorMessage{communicator_messages_id: p.communicator, check_conditions: true}}],
        else: []

    tutorials ++ calls
  end

  defp teleport(spec, player, key) do
    case Map.get(spec.locations, key) do
      nil -> [{:log, :warning, "[Tutorial] no location #{key}"}]
      loc -> [{:teleport, player.guid, Map.take(loc, [:world_id, :zone_id, :position, :rotation])}]
    end
  end

  # The departure: the recorded retail scenes, in the order the captures show them (the Nexus intro, then the
  # arkship exit), played around the player (`BezgelorWorld.Cinematic.Recorded`), then the drop to Nexus when
  # they end (`{:timer, {:depart, guid}, ms, actions}`, run by the map script).
  @departure_scenes %{
    1537 => [{"gc195_w3460_45033", 45_033}, {"gc071_w3460_20600_exile", 20_600}],
    1634 => [{"gc196_w3460_52034", 52_034}, {"gc071_w3460_20600", 20_600}]
  }

  defp depart(spec, player, key) do
    case Map.get(@departure_scenes, spec.world_id) do
      nil ->
        travel(spec, player, key)

      scenes ->
        total = scenes |> Enum.map(&elem(&1, 1)) |> Enum.sum()

        for({name, _ms} <- scenes, do: {:cinematic, player.guid, {BezgelorWorld.Cinematic.Recorded, name}}) ++
          [{:timer, {:depart, player.guid}, total + 1_000, travel(spec, player, key)}]
    end
  end

  defp travel(spec, player, key) do
    case Map.get(spec.destinations, key) do
      nil -> [{:log, :warning, "[Tutorial] no destination #{key}"}]
      loc -> [{:log, :info, "[Tutorial] #{player.name} departs for #{loc.label}"}, {:teleport, player.guid, Map.take(loc, [:world_id, :zone_id, :position, :rotation])}]
    end
  end

  defp state(quests, id) do
    case quests.(id) do
      {state, _} -> state
      nil -> nil
    end
  end

  defp objective_done?(quests, quest_id, index) do
    with {_state, progress} <- quests.(quest_id),
         {:ok, info} <- Info.get(quest_id),
         %{} = o <- Enum.at(info.objectives, index) do
      Enum.at(progress, index, 0) >= Info.max_progress(o)
    else
      _ -> false
    end
  end

  defp near?(%{position: {x1, y1, z1}}, %{position: {x2, y2, z2}}),
    do: :math.sqrt((x1 - x2) ** 2 + (y1 - y2) ** 2 + (z1 - z2) ** 2) <= @use_range

  defp near?(_, _), do: false
end
