defmodule BezgelorWorld.Zone.FinalShowdownTest do
  @moduledoc """
  The Final Showdown (3930, First Strike Mine, Algoroc), player reports 160, 534, 924, 1092, 1309:
  the Strange Lever (Creature2 17463) did not open the way into the hidden chamber (its spell only
  signals retail's script; the Explorer Door is a map prop nobody opens), and the chamber's and the
  lair's steps (6570, 6571) completed at the quest's shared marker in the mine instead, so nobody
  reached Morek Throg (0 completions on production).

  Now the lever takes a player on the quest into the chamber (`objective_teleports.json`), meeting
  Judge Kain there (6570) and walking to the lair's way in (6571) count where the quest's directions
  put them (`designed_quest_areas.json`), and the second moves the player into the lair.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.ObjectiveTeleports
  alias BezgelorWorld.Quest.{Info, MemoryStore, ObjectiveRules}
  alias BezgelorWorld.Zone.Instance

  @quest 3930
  # By the Strange Lever (spawn at 3939.7 -1043.1 -3837.0; its spell reaches 5 m), where the players of
  # reports 160 and 924 stood.
  @at_lever {3937.5, -1044.9, -3840.0}
  # The chamber's entry (WorldLocation2 27095) and the lair's way in (27102), in zone 996.
  @chamber {3781.110352, -1080.738037, -3929.220459}
  @lair_way_in {3766.904785, -1080.987061, -3971.733154}
  # The lair's landing (WorldLocation2 28425).
  @lair {3777.5, -1130.8, -4176.0}

  setup do
    id = 75_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)
    {:ok, id: id}
  end

  defp objective(id) do
    {:ok, info} = Info.get(@quest)
    Enum.find(info.objectives, &(&1.id == id))
  end

  defp progress(id), do: get_in(MemoryStore.dump(id), [:quests, @quest, :objectives])

  defp in_mine(id, at) do
    zone = start_zone(world_id: 51, instance_id: 850_000 + System.unique_integer([:positive]))

    guid =
      enter(zone, connection(), id: id, position: at, character: [level: 12], health: 1_000_000)

    collect_packets(200)
    {zone, guid}
  end

  test "the Strange Lever takes a player on the quest into the hidden chamber and counts", %{
    id: id
  } do
    MemoryStore.save_quest(id, %{
      id: @quest,
      state: 1,
      flags: 2,
      objectives: [0, 0, 0, 0],
      reset: nil
    })

    {zone, guid} = in_mine(id, @at_lever)
    assert [lever | _] = creatures_of(zone, 17_463, @at_lever, 10.0)

    Instance.activate_unit(zone, guid, lever.entity.guid, :cast, 1)

    assert_receive {:teleport_to, location}, 8_000
    assert location.world_id == 51
    assert location.world_zone == 996
    assert dist(location.position, @chamber) < 0.01
    assert hd(progress(id)) == 1
    refute_receive {:teleport_to, _}, 1_000
  end

  test "the lever moves nobody without the quest" do
    assert ObjectiveTeleports.exit_unit(17_463, nil) == nil
    assert ObjectiveTeleports.exit_unit(17_463, %{quests: %{}}) == nil
  end

  test "in the chamber, meeting Judge Kain counts at its entry, and the lair's way in at its place" do
    assert ObjectiveRules.at_location?(objective(6570), 51, @chamber)
    assert ObjectiveRules.at_location?(objective(6571), 51, @lair_way_in)
    # 45 m apart: arriving in the chamber is not entering the lair.
    refute ObjectiveRules.at_location?(objective(6571), 51, @chamber)
  end

  test "walking to the lair's way in moves the player into the lair", %{id: id} do
    MemoryStore.save_quest(id, %{
      id: @quest,
      state: 1,
      flags: 2,
      objectives: [1, 0, 0, 0],
      reset: nil
    })

    # A step away from the chamber's entry (by Judge Kain, 29 m on), then into it.
    {zone, guid} = in_mine(id, {3788.4, -1080.4, -3900.0})
    Instance.player_moved(zone, guid, {3788.4, -1080.4, -3901.0}, nil)
    refute_receive {:teleport_to, _}, 300
    assert progress(id) == [1, 0, 0, 0]

    Instance.player_moved(zone, guid, @chamber, nil)
    assert eventually(fn -> Enum.at(progress(id), 1) == 1 end, 4_000)
    refute_receive {:teleport_to, _}, 500

    Instance.player_moved(zone, guid, @lair_way_in, nil)
    assert eventually(fn -> Enum.at(progress(id), 2) == 1 end, 4_000)
    assert_receive {:teleport_to, location}, 4_000
    assert location.world_id == 51
    assert dist(location.position, @lair) < 1.0
    # Morek Throg's captured spawn is in reach on foot (128 m, the same level).
    assert dist(location.position, {3650.123, -1130.085, -4192.389}) < 130.0
  end

  defp dist({ax, ay, az}, {bx, by, bz}),
    do: :math.sqrt((ax - bx) ** 2 + (ay - by) ** 2 + (az - bz) ** 2)
end
