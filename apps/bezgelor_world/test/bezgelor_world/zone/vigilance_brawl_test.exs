defmodule BezgelorWorld.Zone.VigilanceBrawlTest do
  @moduledoc """
  "Vigilance" (6604, Dominion, level 6), QuestObjective 11553 "Break up the fighting at The Emperor's
  Blessing": ActivateEntity over TargetGroup 7574, Cadet Catian 31007 alone. Catian has no activate
  spell, prompt or gossip, and his faction (Dominion NPC 170) is Beloved to the Dominion player, so a
  live client sends nothing for him: no press, no talk, no attack (player reports 434, 444, 619 and
  620). 1.1.1 credited a talk to Defender Velio 31830, which the client does not send while the step is
  active either; only the bots, which send the packet directly, finished it.

  The step is done by stepping in between the two brawling cadets: the movement a client does send
  (ClientEntityCommand positions) that comes within 5 m of Catian's spawn point
  (`ObjectiveRules.approach_radius/1`, the column of `Zone.PassThrough`). Then the next step, "Ask a
  Patron", is a talk to Velio, which the client offers once that TalkTo is the active step.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Zone.Instance

  # creature_spawns.json, world 22 (The Emperor's Blessing, Lightreach Mission).
  @catian {-2353.711, -772.1517, -3505.758}
  @velio {-2355.839, -772.0804, -3504.034}
  # Where player report 444 was filed, 3.4 m from Catian.
  @report_spot {-2357.0, -772.3, -3506.4}
  # 12 m west of Catian, the way in.
  @way_in {-2365.7, -772.1, -3505.8}

  setup do
    id = 70_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    # Quest 6604 accepted with its first four steps done: the player has searched the tavern (10308,
    # EnterZone 2876), and Velio has called for help (CommunicatorMessages 5142).
    MemoryStore.save_quest(id, %{
      id: 6604,
      state: 1,
      flags: 2,
      objectives: [1, 1, 1, 1, 0, 0],
      reset: nil
    })

    zone = start_zone(world_id: 22, instance_id: 800_000 + System.unique_integer([:positive]))
    {:ok, id: id, zone: zone}
  end

  defp objectives(id),
    do: (id |> MemoryStore.dump() |> get_in([:quests, 6604]) || %{})[:objectives]

  # A client's position updates, 0.875 m apart (125 ms at 7 m/s), from `from` to `to`.
  defp walk(zone, guid, {fx, fy, fz} = from, {tx, ty, tz} = to) do
    steps = max(1, ceil(distance(from, to) / 0.875))

    for i <- 1..steps do
      t = i / steps

      Instance.player_moved(
        zone,
        guid,
        {fx + t * (tx - fx), fy + t * (ty - fy), fz + t * (tz - fz)},
        nil
      )
    end

    _ = Instance.info(zone)
    :ok
  end

  defp distance({x1, _, z1}, {x2, _, z2}), do: :math.sqrt((x1 - x2) ** 2 + (z1 - z2) ** 2)

  test "the units stand where the step names them" do
    assert distance(@catian, @velio) < 3.0
    assert distance(@catian, @report_spot) < 5.0
    assert distance(@catian, @way_in) > 10.0
  end

  test "walking up to the brawl breaks it up; then Velio answers the question", %{
    id: id,
    zone: zone
  } do
    [catian] = creatures_of(zone, 31_007, @catian, 1.0)
    [velio] = creatures_of(zone, 31_830, @velio, 1.0)

    guid =
      enter(zone, connection(), id: id, position: @way_in, character: [level: 6], health: 1_000)

    collect_packets(200)

    # Inside the tavern but still 7 m from Catian: the brawl goes on.
    walk(zone, guid, @way_in, {-2360.7, -772.1, -3505.8})
    assert objectives(id) == [1, 1, 1, 1, 0, 0]

    # The bots' shortcut (a talk to Velio during the brawl) gives nothing.
    Instance.entity_interact(zone, guid, velio.entity.guid)
    _ = Instance.info(zone)
    assert objectives(id) == [1, 1, 1, 1, 0, 0], "a talk to Velio broke up the fight"

    # Stepping in between the cadets, where a player stood in report 444.
    walk(zone, guid, {-2360.7, -772.1, -3505.8}, @report_spot)

    assert objectives(id) == [1, 1, 1, 1, 1, 0],
           "coming up to Cadet Catian did not break up the fight"

    # Catian stays for the player (he is no captive or scenery object to take away).
    catian_guid = catian.entity.guid
    refute_receive {:connection_message, {:hide_creature, ^catian_guid}}, 300

    # Ask a Patron (10515): the talk to Velio the client now offers.
    Instance.entity_interact(zone, guid, velio.entity.guid)
    _ = Instance.info(zone)
    assert objectives(id) == [1, 1, 1, 1, 1, 1]
  end

  test "the brawl is not broken up from across the room", %{id: id, zone: zone} do
    guid =
      enter(zone, connection(), id: id, position: @way_in, character: [level: 6], health: 1_000)

    collect_packets(200)

    # Round three sides of the brawl, 6.5 m or more from Catian all the way.
    path = [
      @way_in,
      {-2365.7, -772.1, -3512.5},
      {-2347.2, -772.1, -3512.5},
      {-2347.2, -772.1, -3499.2},
      {-2360.0, -772.1, -3499.2}
    ]

    path |> Enum.chunk_every(2, 1, :discard) |> Enum.each(fn [a, b] -> walk(zone, guid, a, b) end)
    assert objectives(id) == [1, 1, 1, 1, 0, 0]
  end
end
