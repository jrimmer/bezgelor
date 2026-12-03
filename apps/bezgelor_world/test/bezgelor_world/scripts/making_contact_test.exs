defmodule BezgelorWorld.Scripts.MakingContactTest do
  @moduledoc """
  Making Contact (6969): the attackers step (12713, index 4) could never be done, because
  nothing spawned its N22 Extractor (33184, the only unit of the objective's TargetGroup 3979). The
  Exile story stopped at level 10. `BezgelorWorld.Scripts.MakingContact` brings a wave of extractors
  into the Augmentation Chamber for a player who has met the Avatar (12715, index 3); killing one
  completes the step. The wave comes back after a relog, a death or a trip out of the chamber, and a
  character already stuck at the step gets one too.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Faction
  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Scripts.MakingContact
  alias BezgelorWorld.Zone.Instance

  @world 51
  @quest 6969
  @extractor 33_184
  # The chamber floor by the Avatar (WorldLocation2 25498) and the chamber pad (26540).
  @chamber_floor {2810.37, -1303.281, -1478.673}
  @chamber_pad {2810.014, -1302.979, -1433.131}
  # The camp's pad (WorldLocation2 25326), 340 m above.
  @camp {2658.0, -947.3, -1740.8}
  # WorldLocation2 25908 (QuestDirection 169 of 12713).
  @fight {2809.775, -1304.88, -1467.855}

  describe "at_step?/2" do
    test "the Avatar met and no attacker killed" do
      assert MakingContact.at_step?(1, [1, 1, 1, 1, 0, 0])
      assert MakingContact.at_step?(1, %{3 => 1})
      refute MakingContact.at_step?(1, [1, 1, 1, 0, 0, 0])
      refute MakingContact.at_step?(1, [1, 1, 1, 1, 1, 0])
      refute MakingContact.at_step?(2, [1, 1, 1, 1, 1, 1])
      refute MakingContact.at_step?(nil, nil)
    end
  end

  test "the wave stands where the objective's direction points" do
    for position <- MakingContact.wave_positions() do
      assert distance(position, @fight) <= 15.0
    end

    assert MakingContact.wave_size() >= 1
  end

  describe "in the zone" do
    setup do
      id = 70_000 + System.unique_integer([:positive])
      MemoryStore.reset(id)
      on_exit(fn -> MemoryStore.reset(id) end)

      zone =
        start_zone(
          world_id: @world,
          instance_id: 800_000 + System.unique_integer([:positive]),
          scripts: [{:map, :all, MakingContact, nil}]
        )

      %{id: script} = script(zone, "MakingContact")
      hold_timers(zone, script)

      {:ok, id: id, zone: zone}
    end

    defp save(id, objectives),
      do:
        MemoryStore.save_quest(id, %{
          id: @quest,
          state: 1,
          flags: 2,
          objectives: objectives,
          reset: nil
        })

    defp check(zone), do: trigger(zone, "MakingContact", :on_timer, [:check, nil])

    defp attackers(zone),
      do: zone |> creatures_of(@extractor, @fight, 40.0) |> Enum.filter(&(&1.ai.state != :dead))

    defp quest(id), do: id |> MemoryStore.dump() |> get_in([:quests, @quest])

    test "a character already stuck at the step finds the attackers; killing one completes it", %{
      id: id,
      zone: zone
    } do
      save(id, [1, 1, 1, 1, 0, 0])

      guid =
        enter(zone, connection(),
          id: id,
          position: @chamber_floor,
          character: [level: 10],
          health: 10_000
        )

      collect_packets(200)

      check(zone)
      assert eventually(fn -> length(attackers(zone)) == MakingContact.wave_size() end, 3_000)

      [first | _] = attackers(zone)
      player = %{type: :player, faction: 166, level: 10}
      unit = %{type: :creature, faction: first.entity.faction, creature_id: @extractor}

      assert Faction.units_hostile?(player, unit),
             "faction #{first.entity.faction} is not hostile to an Exile"

      damage(zone, first.entity.guid, guid, 10_000_000)

      assert eventually(
               fn ->
                 case quest(id) do
                   %{objectives: objectives} -> Enum.at(objectives, 4) == 1
                   _ -> false
                 end
               end,
               3_000
             ),
             "12713 not credited: #{inspect(quest(id))}"
    end

    test "no attackers before the Avatar is met", %{id: id, zone: zone} do
      save(id, [1, 1, 1, 0, 0, 0])

      enter(zone, connection(),
        id: id,
        position: @chamber_floor,
        character: [level: 10],
        health: 10_000
      )

      collect_packets(200)

      check(zone)
      Process.sleep(300)
      assert attackers(zone) == []
    end

    test "leaving the chamber takes the wave away; coming back brings it again", %{
      id: id,
      zone: zone
    } do
      save(id, [1, 1, 1, 1, 0, 0])

      guid =
        enter(zone, connection(),
          id: id,
          position: @chamber_pad,
          character: [level: 10],
          health: 10_000
        )

      collect_packets(200)

      check(zone)
      assert eventually(fn -> length(attackers(zone)) == MakingContact.wave_size() end, 3_000)

      Instance.player_moved(zone, guid, @camp, nil)
      _ = Instance.info(zone)
      check(zone)
      assert eventually(fn -> attackers(zone) == [] end, 3_000)

      Instance.player_moved(zone, guid, @chamber_pad, nil)
      _ = Instance.info(zone)
      check(zone)
      assert eventually(fn -> length(attackers(zone)) == MakingContact.wave_size() end, 3_000)
    end

    test "a live wave is not doubled", %{id: id, zone: zone} do
      save(id, [1, 1, 1, 1, 0, 0])

      enter(zone, connection(),
        id: id,
        position: @chamber_floor,
        character: [level: 10],
        health: 10_000
      )

      collect_packets(200)

      check(zone)
      assert eventually(fn -> length(attackers(zone)) == MakingContact.wave_size() end, 3_000)
      check(zone)
      Process.sleep(300)
      assert length(attackers(zone)) == MakingContact.wave_size()
    end
  end

  defp distance({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) * (x1 - x2) + (y1 - y2) * (y1 - y2) + (z1 - z2) * (z1 - z2))
end
