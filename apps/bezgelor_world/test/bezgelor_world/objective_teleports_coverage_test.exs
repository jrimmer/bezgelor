defmodule BezgelorWorld.ObjectiveTeleportsCoverageTest do
  @moduledoc """
  Every teleporter step, at every level, has something that moves the player (bez-8ta3). Each
  teleporter fix so far answered one player report; this test fails for the next gap first.

  A teleporter step is a quest objective whose text, with its creature links spelled out, says to
  use, take, enter, ride, launch, go through or activate a teleporter, transporter, portal,
  teleport pad or transport ship (the reading of `tools/objective_teleports/generate.py`). Each
  step must be one of:

    * a destination in `objective_teleports.json` (hand-written or generated);
    * a claim under `covered` in that file (an Eldan teleporter, a moving unit, an instance
      portal, the step's own unit), which this test checks against the server's own data;
    * skipped on purpose (`skipped`: the arkship tutorials, a level-1 placeholder quest).

  A gap (`to: null`) is a failure, as is a step with nothing at all: a teleporter step is a critical
  part of its quest. `@missing` says, for each gap still open, what the data lacks and what would
  settle it; it is the failure's explanation, not an allow-list.

  `tools/objective_teleports/generate.py` writes the file; a new step makes this test fail until
  the generator (or a hand entry) covers it.
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.{ObjectiveTeleports, Teleporters}
  alias BezgelorWorld.Quest.Info

  @max_level 50
  @near 30.0
  # The same reading as tools/objective_teleports/generate.py (keep the two in step).
  @step ~r/\b(use|take|enter|go through|step onto|step on|ride|launch|activate)\b[^.]{0,40}?\b(teleporters?|transporter|portal|teleport pad|transport ship)\b/i
  # Spell4Effects types that move the target (Teleport, RapidTransport, HousingTeleport, HousingEscape).
  @move_effects [0x41, 0x42, 0x6E, 0x7B]
  @objective_keys [
    :objective0,
    :objective01,
    :objective02,
    :objective03,
    :objective04,
    :objective05
  ]
  @marker_keys [
    :worldLocationsIdIndicator00,
    :worldLocationsIdIndicator01,
    :worldLocationsIdIndicator02,
    :worldLocationsIdIndicator03
  ]

  # The gaps still open (`to: null`) and what each lacks. Each one fails the test; this map only says
  # why, so the failure reads as a work list (docs/design/designed-values.md, "Objective teleports: the
  # steps still without a mover"). "No captured spawns" means the capture holds no unit in that world.
  @missing %{
    11518 =>
      "6794 The Sunken Temple (9): the direction points at the transporter (WorldLocation2 24445, " <>
        "Boon of Hydris) and the next objectives stay in the same zone at the same height; where it " <>
        "leads, or whether it moves the player at all, is not in the data",
    9621 =>
      "6273 Deadman's Landing (50): an EnterZone step (1457, credited on arrival) with no unit to key a " <>
        "move on: Halon Ring (world 1068) has no captured spawns, so the High Stakes teleporter " <>
        "(WorldLocation2 21262) is missing, and no table names where it lands",
    10025 =>
      "6483 Deadman's Landing (50): as 9621 (the Exile quest; the same teleporter and EnterZone 1457)",
    12646 =>
      "6943 On Shaky Ground (48): a capture mechanic (the Teleport Pad Console 33652 and the Mutated " <>
        "creatures' Spell4 36502), not a move of the player in the data; world 1629 has no captured " <>
        "spawns, so none of its units exist",
    13526 =>
      "7438 Infiltrator's Demise (50): world 2997 has no captured spawns (the Exo-Lab 22 Teleport Pads " <>
        "36209 and 36210 are missing) and nothing names the landing inside the lab (WorldZone 4396 " <>
        "exits at the step's own marker outside, 28467); a way in with no exit pad would keep players in",
    13533 => "7440 Intruder's Demise (50): as 13526 (the Exile quest; the same pads and lab)",
    14210 =>
      "7856 Glimmers of Life (29): the landing is in the data (QuestDirection 522: the forest end " <>
        "WorldLocation2 32457 below the Camp Woodview pad 32430), but the way back up has nothing to key " <>
        "on (Farside, world 1421, has no captured spawns, and the forest end is no step): a way in alone " <>
        "would leave players at the bottom of the dome",
    14381 =>
      "7857 Measuring Life (29): as 14210, by Silvos Overlook (QuestDirection 523: forest end 32462 " <>
        "below the pad 32435)",
    14382 =>
      "7768 The Megadroids (40): the cave portal and its way back are an Eldan pad pair on the branch " <>
        "fix/megadroids-exit (eldan_teleporters.json, into the lab's entry hall at WorldLocation2 32466); " <>
        "regenerating this table after it merges covers the step",
    15134 =>
      "8173 Solid Gold Gangster (35): the landing is in the client (Spell4 42795 'To the Alternator's " <>
        "Ship', WorldLocation2 34086), but the way back (15323) has no unit, so a way in alone would " <>
        "keep players aboard",
    15323 =>
      "8173 Solid Gold Gangster (35): ActivateEntity of 'Enter the Transport Ship' (Creature2 42433), " <>
        "whose own spell teleports (Spell4 42796 to WorldLocation2 34085), but Murkmire has no captured " <>
        "spawns: the unit needs a spawn in the Main Corridor (QuestDirection 491's entry, WorldLocation2 " <>
        "34087)",
    15771 =>
      "8793 Expedition: The Starchaser (32): the entrance to an expedition (Space Station Venture, " <>
        "WorldZone 2411, an instance with no data here); the transport ship at Sovereign's Landing " <>
        "(WorldLocation2 41069) is not captured (world 1421 has no captured spawns)",
    15773 => "8794 Expedition: The Starchaser (32): as 15771, from Touchdown Site Bravo (37726)",
    16347 =>
      "9068 Occasionally, Power Uncorrupts (50): the Harmonious Portal (Creature2 59643) has no capture " <>
        "and no spell; no table names its landing on the Keeper's Sanctuary, 76 m up (WorldLocation2 " <>
        "41564, the id after the step's marker, is unused; 41565 is the boss), nor the way down (the " <>
        "next step, 18099 'Find a way down', has no mechanism in the data)",
    16355 =>
      "9063 Psychic Rescue in Progress (50): the Psionic Portal Dynamo (60192) opens the portal (Spell4 " <>
        "56247 'Open Portal', Activate only); the portal at the dynamo is not captured, so the dynamo is " <>
        "the only unit to key the way in on, and an entry names one objective (this or 16364)",
    16364 =>
      "9063 Psychic Rescue in Progress (50): the way into the Mind of the Globellum (EnterZone 2890) has " <>
        "no zone-2890 landing named (the three Psionic Portals 52961 inside stand at WorldLocation2 " <>
        "41631, 42113 and 42117, the last tagged zone 2889), and the way out cannot be written (16623)",
    16477 => "9122 Psychic Rescue in Progress (50): as 16355 (the Exile dynamo, 60193)",
    16478 => "9122 Psychic Rescue in Progress (50): as 16364",
    16579 =>
      "9122 Psychic Rescue in Progress (50): the way out is the Psionic Portal 52961, one creature for " <>
        "both factions whose return spots differ (WorldLocation2 42126 for 9122, 41667 for 9063), and " <>
        "ObjectiveTeleports keys an exit unit by its creature alone",
    16623 => "9063 Psychic Rescue in Progress (50): as 16579 (returns to WorldLocation2 41667)",
    18150 =>
      "9229 Scorched Wings (50): no teleporter unit is captured in the Nursery Tower (WorldLocation2 " <>
        "45553), and no table names its landing in Scorchwing's Landing, 77 m up (45554, the id after " <>
        "the step's marker, is unused; 43606 is the boss), nor a way back",
    18219 =>
      "9501 The Arkship Heist (50): leads to the Exile arkship museum in world 3023, which has no " <>
        "captured spawns (not the Infused Datacube 59720 the next step needs) and no named arrival or " <>
        "way back; the Illium teleporter 62122 is not captured",
    18220 =>
      "9502 The Arkship Heist (50): as 18219, to the Dominion arkship museum (world 3023, zone 4300), " <>
        "from the Secret Ops Center teleporter 62121"
  }

  setup_all do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/objective_teleports.json")
    {:ok, table: path |> File.read!() |> Jason.decode!()}
  end

  defp text(row) do
    (BezgelorData.Names.text(Map.get(row, :localizedTextIdFull, 0)) || "")
    |> String.replace(~r/<[^>]+>/, "")
    |> then(
      &Regex.replace(~r/\$m?\(creature=(\d+)\)/, &1, fn _, id ->
        case Store.get_creature_full(String.to_integer(id)) do
          {:ok, c} -> Map.get(c, :description) || ""
          _ -> ""
        end
      end)
    )
  end

  defp position(%{position0: x, position1: y, position2: z}), do: {x / 1, y / 1, z / 1}

  # The step's places: its map markers and its direction's markers, as {world, position}.
  defp places(row) do
    ids =
      for(k <- @marker_keys, id = Map.get(row, k, 0), id != 0, do: id) ++
        Store.quest_direction_locations(Map.get(row, :questDirectionId, 0))

    for id <- ids, {:ok, l} <- [Store.get_world_location(id)], do: {l.worldId, position(l)}
  end

  defp steps do
    for q <- Store.list(:quests),
        Map.get(q, :conLevel, 0) <= @max_level,
        key <- @objective_keys,
        id = Map.get(q, key, 0),
        id != 0,
        {:ok, row} <- [Store.get_quest_objective(id)],
        Regex.match?(@step, text(row)),
        do: %{quest: q.id, objective: id, row: row, text: text(row), level: q.conLevel}
  end

  defp skipped?(step, table) do
    worlds = MapSet.new(places(step.row), &elem(&1, 0))

    Enum.any?(table["skipped"], fn s ->
      s["quest"] == step.quest or MapSet.member?(worlds, s["world"])
    end)
  end

  defp moves?(creature_id) do
    case Store.get_creature_full(creature_id) do
      {:ok, c} ->
        (Map.get(c, :instancePortalId) || 0) > 0 or
          Enum.any?(0..3, fn i ->
            spell = Map.get(c, String.to_atom("spell4IdActivate0#{i}")) || 0

            spell > 0 and
              Enum.any?(
                Store.get_spell4_effects(spell),
                &(Map.get(&1, :effectType) in @move_effects)
              )
          end)

      _ ->
        false
    end
  end

  defp spawns_of(creature_id, worlds) do
    designed =
      Path.join(:code.priv_dir(:bezgelor_data), "data/designed_spawns.json")
      |> File.read!()
      |> Jason.decode!()
      |> Map.fetch!("spawns")

    captured =
      for w <- worlds,
          {:ok, zone} <- [Store.get_creature_spawns(w)],
          s <- (zone[:creature_spawns] || []) ++ (zone[:object_spawns] || []),
          s.creature_id == creature_id,
          do: {w, List.to_tuple(Enum.map(s.position, &(&1 / 1)))}

    captured ++
      for s <- designed,
          s["creature_id"] == creature_id,
          s["world_id"] in worlds,
          do: {s["world_id"], List.to_tuple(Enum.map(s["position"], &(&1 / 1)))}
  end

  defp near?(spots, places),
    do:
      Enum.any?(spots, fn {w, p} ->
        Enum.any?(places, fn {pw, pp} -> pw == w and dist(p, pp) <= @near end)
      end)

  defp dist({ax, ay, az}, {bx, by, bz}),
    do: :math.sqrt((ax - bx) ** 2 + (ay - by) ** 2 + (az - bz) ** 2)

  # Why a coverage claim does not hold, or nil when it does. A claim lists its candidates (several pads or
  # portals can stand by a step: the Combat Training Room's four, lit for different quests); each must be
  # a real mover by the step, and the drill (Zone.ObjectiveTeleportsDrillTest) finds the one that works.
  defp refute_claim(%{"by" => "eldan", "ids" => ids}, step) when ids != [] do
    Enum.find_value(ids, fn id ->
      case Teleporters.get(id) do
        nil ->
          "Eldan teleporter #{id} is not in eldan_teleporters.json"

        t ->
          unless near?([{t.world_id, t.position}], places(step.row)),
            do: "#{id}'s pad is not within #{@near} of the step"
      end
    end)
  end

  defp refute_claim(%{"by" => "unit", "creatures" => cs}, step) when cs != [] do
    places = places(step.row)
    worlds = places |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

    Enum.find_value(cs, fn c ->
      cond do
        not moves?(c) ->
          "Creature2 #{c} does not move the player"

        not near?(spawns_of(c, worlds), places) ->
          "no spawn of Creature2 #{c} within #{@near} of the step"

        true ->
          nil
      end
    end)
  end

  defp refute_claim(%{"by" => "own_unit", "creatures" => [c]}, step) do
    cond do
      step.row.type != 12 or step.row.data != c -> "the step does not activate Creature2 #{c}"
      not moves?(c) -> "Creature2 #{c} does not move the player"
      true -> nil
    end
  end

  defp refute_claim(%{"by" => "portal", "creatures" => [c], "world" => w}, step) do
    worlds = step.row |> places() |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

    cond do
      step.row.type != 17 ->
        "a portal claim is for an EnterZone step"

      get_in(BezgelorData.Instances.portals(), [c, :world_id]) != w ->
        "Creature2 #{c} is not a portal into world #{w}"

      spawns_of(c, worlds) == [] ->
        "Creature2 #{c} does not stand in the step's world"

      true ->
        nil
    end
  end

  defp refute_claim(%{"by" => "objective_teleports"}, step) do
    table = ObjectiveTeleports.all()
    entries = table.by_quest |> Map.get(step.quest, []) |> Enum.map(& &1.objective)
    units = table.units |> Map.values() |> Enum.map(& &1.objective)

    unless step.objective in entries or step.objective in units,
      do: "no objective_teleports entry for objective #{step.objective}"
  end

  defp refute_claim(claim, _step), do: "unknown claim #{inspect(claim)}"

  test "every teleporter step has something that moves the player", %{table: table} do
    destinations = for e <- table["teleports"], e["to"] != nil, do: e["objective"]
    # (An exit unit with no destination, the way back from Celestion, is no step's gap.)
    gaps = for e <- table["teleports"], e["to"] == nil, e["objective"] != nil, do: e["objective"]
    claims = Map.new(table["covered"], &{&1["objective"], &1})

    found = steps()
    assert length(found) > 30, "the step reading found only #{length(found)} steps"

    problems =
      for step <- found, not skipped?(step, table), reduce: [] do
        acc ->
          cond do
            step.objective in destinations ->
              acc

            step.objective in gaps ->
              why = Map.get(@missing, step.objective, "an undocumented gap")
              ["#{step.objective} (quest #{step.quest}) has no mover: #{why}" | acc]

            claim = claims[step.objective] ->
              case refute_claim(claim, step) do
                nil -> acc
                why -> ["#{step.objective} (quest #{step.quest}): #{why}" | acc]
              end

            true ->
              [
                "#{step.objective} (quest #{step.quest}, level #{step.level}) '#{step.text}' has no mover; " <>
                  "run tools/objective_teleports/generate.py"
                | acc
              ]
          end
      end

    assert problems == [], Enum.join(Enum.reverse(problems), "\n")
  end

  test "every open gap says what it lacks, and no closed one is still described", %{table: table} do
    gaps = for e <- table["teleports"], e["to"] == nil, e["objective"] != nil, do: e["objective"]
    assert Enum.sort(gaps) == Enum.sort(Map.keys(@missing))
  end

  test "each entry names its quest's objective, an existing unit and a destination that resolves",
       %{table: table} do
    parsed = ObjectiveTeleports.parse(table)
    by_quest = parsed.by_quest |> Map.values() |> List.flatten()
    units = Map.values(parsed.units)

    for e <- table["teleports"] do
      # An exit unit with no quest (a door and its way back) serves anyone.
      info =
        if e["quest"] == nil and e["creature"] != nil and e["objective"] == nil do
          nil
        else
          assert {:ok, info} = Info.get(e["quest"]), "quest #{e["quest"]}"
          info
        end

      if e["objective"],
        do:
          assert(
            e["objective"] in Enum.map(info.objectives, & &1.id),
            "objective #{e["objective"]} of #{e["quest"]}"
          )

      if e["creature"], do: assert({:ok, _} = Store.get_creature_full(e["creature"]))

      case e["to"] do
        nil ->
          assert is_binary(e["unknown"]), "a gap says why"

        %{"world_location" => id} ->
          assert {:ok, _} = Store.get_world_location(id), "WorldLocation2 #{id}"

        %{"world_id" => _, "position" => [_, _, _]} ->
          :ok
      end

      if e["to"] != nil do
        loaded = if e["creature"], do: units, else: by_quest

        assert Enum.any?(
                 loaded,
                 &(&1.objective == e["objective"] and &1.creature == e["creature"])
               ),
               "#{inspect(e["label"])} loads"
      end

      assert e["provenance"] in ["derived", "guess"]
      assert is_binary(e["derived"] || e["unknown"])
    end
  end

  # A destination is not buried: never between 2 and 20 units under the terrain. Above the terrain is
  # something the terrain does not hold (Star-Comm Station's surface pad, WorldLocation2 19317, is 40.7
  # above it; Darkwhisper Enclave's marker 26686, 15.8): the client's own markers stand on its own
  # structures. Far under the terrain is inside (a lab or a vault under the hillside).
  @tag :terrain
  test "a destination is not under the ground", %{table: table} do
    parsed = ObjectiveTeleports.parse(table)

    for e <- List.flatten(Map.values(parsed.by_quest)) ++ Map.values(parsed.units),
        {x, y, z} = e.to.position,
        ground = BezgelorData.Terrain.height_at(e.to.world_id, x, z),
        is_number(ground),
        y - ground > -20.0 do
      assert y - ground >= -2.0,
             "#{e.label} lands #{Float.round(y - ground, 1)} units under the terrain (#{inspect(e.to.position)})"
    end
  end
end
