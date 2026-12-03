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
    * a known gap (`to: null`, listed here with the reason);
    * skipped on purpose (`skipped`: the arkship tutorials, a level-1 placeholder quest).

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

  # Steps nothing in the data places a destination for. "The Sunken Temple" (6794): the direction
  # points at the transporter (WorldLocation2 24445, Boon of Hydris) and the next objectives stay in
  # the same zone at the same height; where it leads, or whether it is needed, is open. The others are
  # above level 15, listed when the reading was brought to every level: no rule derives where they go.
  @known_gaps [
    11518,
    # 6273 Deadman's Landing (50): the teleporter from High Stakes
    9621,
    # 6483 Deadman's Landing (50): the teleporter from High Stakes
    10025,
    # 6943 On Shaky Ground (48): the teleporter pads at the Cybernetic Glade
    12646,
    # 7438 Infiltrator's Demise (50): the teleporter into Exo-Lab 22
    13526,
    # 7440 Intruder's Demise (50): the teleporter into Exo-Lab 22
    13533,
    # 7856 Glimmers of Life (29): the teleporter to the Beryl Forest
    14210,
    # 7857 Measuring Life (29): the teleporter to the Beryl Forest
    14381,
    # 7768 The Megadroids (40): the cave portal into Primal Kinesis Lab 9
    14382,
    # 8003 Ikthian Expressway (45): the teleporter back to Nightwatch Enclave
    14597,
    # 8080 Ikthian Expressway (45): the teleporter back to Mimicry Junction
    14599,
    # 8173 Solid Gold Gangster (35): the transport ship to Lady Lugwrench
    15134,
    # 8173 Solid Gold Gangster (35): the transport ship back from Lady Lugwrench
    15323,
    # 8793 Expedition: The Starchaser (32): the transport ship to Space Station Venture
    15771,
    # 8794 Expedition: The Starchaser (32): the transport ship to Space Station Venture
    15773,
    # 9068 Occasionally, Power Uncorrupts (50): the Harmonious Portal to the Keeper's Sanctuary
    16347,
    # 9063 Psychic Rescue in Progress (50): the Psionic Portal Dynamo; the next marker is 3.8 units away
    16355,
    # 9063 Psychic Rescue in Progress (50): the Psionic Portal into the Mind of the Globellum
    16364,
    # 9122 Psychic Rescue in Progress (50): the Psionic Portal Dynamo; the next marker is 5.3 units away
    16477,
    # 9122 Psychic Rescue in Progress (50): the Psionic Portal into the Mind of the Globellum
    16478,
    # 9122 Psychic Rescue in Progress (50): the Psionic Portal out of the Mind of the Globellum
    16579,
    # 9063 Psychic Rescue in Progress (50): the Psionic Portal out of the Mind of the Globellum
    16623,
    # 9229 Scorched Wings (50): the teleporter in the Nursery Tower
    18150,
    # 9501 The Arkship Heist (50): the teleporter in the Enigma Chamber to the Gambler's Ruin
    18219,
    # 9502 The Arkship Heist (50): the teleporter in the Secret Ops Center to the Destiny
    18220
  ]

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
              if step.objective in @known_gaps,
                do: acc,
                else: ["#{step.objective} (quest #{step.quest}) is an undocumented gap" | acc]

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
    assert Enum.sort(gaps) == Enum.sort(@known_gaps)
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
