defmodule BezgelorWorld.Quest.HorizonTeleporterTest do
  @moduledoc """
  Reports 1151, 1844, 1935, 1983, 1995, 2113, 2131: "Horizon" (6959) stops at "Wait as the Teleporter is
  constructed" (QuestObjective 13760, sequential after the materials, 13759). Its only unit is the
  invisible "Building Teleporter" 36601 beside the materials; retail's wait was a server script. As a
  recording of the quest shows, the step is done 5 s after the materials are in, and the player does not
  move (`BezgelorWorld.Scripts.HorizonTeleporter`; docs/design/designed-values.md, Quests; switch
  `construction_wait_steps`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.{MemoryStore, ObjectiveRules}
  alias BezgelorWorld.Scripts.HorizonTeleporter
  alias BezgelorWorld.Spell.Unit

  @quest 6959
  @unit 36_601
  # The Materials (36597), 2.9 m from where report 1983 stood.
  @materials 36_597
  # WorldZone 1675, the quest's zone.
  @northeastern_celestion 1675
  # Where report 1983 stood, 1 m from the materials.
  @reporter {1891.4, -737.0, -3405.6}
  # The top of the climb, 60 m from the construction.
  @away {1831.0, -737.0, -3406.0}

  setup do
    id = 75_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    # A test zone runs only the scripts it is given.
    zone =
      start_zone(
        world_id: 51,
        instance_id: 846_000 + System.unique_integer([:positive]),
        scripts: [{:map, :all, HorizonTeleporter, nil}]
      )

    {:ok, id: id, zone: zone}
  end

  # Retail, from the recording: the materials used, the step reads "Wait as the Teleporter is
  # constructed" while the build animation plays, and about 5 s later the quest is done.
  test "the materials used, the wait is done about 5 s later without a move", %{
    id: id,
    zone: zone
  } do
    seed(id, [1, 1, 1, 0, 0])
    guid = enter(zone, connection(), id: id, position: @reporter, character: [level: 13])
    [materials] = creatures_of(zone, @materials, @reporter, 10.0)
    :ok = Instance.activate_unit(zone, guid, materials.entity.guid)

    assert eventually(fn -> objectives(id) == [1, 1, 1, 1, 0] end, 5_000), inspect(objectives(id))
    Process.sleep(3_500)
    assert objectives(id) == [1, 1, 1, 1, 0], "the wait ended before the construction had played"
    assert eventually(fn -> objectives(id) == [1, 1, 1, 1, 1] end, 3_000), inspect(objectives(id))
  end

  test "entering a zone during the construction does not start it again", %{id: id, zone: zone} do
    seed(id, [1, 1, 1, 0, 0])
    guid = enter(zone, connection(), id: id, position: @reporter, character: [level: 13])
    [materials] = creatures_of(zone, @materials, @reporter, 10.0)
    :ok = Instance.activate_unit(zone, guid, materials.entity.guid)

    assert eventually(fn -> objectives(id) == [1, 1, 1, 1, 0] end, 5_000), inspect(objectives(id))
    Process.sleep(3_000)
    Instance.zone_entered(zone, guid, @northeastern_celestion)
    assert eventually(fn -> objectives(id) == [1, 1, 1, 1, 1] end, 3_000), inspect(objectives(id))
  end

  test "a player held at the wait gets the construction's wait on entering a zone, without a move",
       %{id: id, zone: zone} do
    seed(id, [1, 1, 1, 1, 0])
    guid = enter(zone, connection(), id: id, position: @away, character: [level: 13])
    Instance.zone_entered(zone, guid, @northeastern_celestion)
    Process.sleep(3_500)
    assert objectives(id) == [1, 1, 1, 1, 0]
    assert eventually(fn -> objectives(id) == [1, 1, 1, 1, 1] end, 3_000), inspect(objectives(id))
  end

  test "coming up to the construction does not finish the wait before it has played",
       %{id: id, zone: zone} do
    seed(id, [1, 1, 1, 1, 0])
    guid = enter(zone, connection(), id: id, position: @away, character: [level: 13])
    Instance.player_moved(zone, guid, @reporter, nil)
    Process.sleep(2_000)
    assert objectives(id) == [1, 1, 1, 1, 0]
  end

  test "not before the materials are used", %{id: id, zone: zone} do
    seed(id, [1, 1, 1, 0, 0])
    guid = enter(zone, connection(), id: id, position: @reporter, character: [level: 13])
    Instance.zone_entered(zone, guid, @northeastern_celestion)
    Process.sleep(6_500)
    assert objectives(id) == [1, 1, 1, 0, 0]
  end

  test "the Building Teleporter is no approach unit; another approach unit keeps 4 m" do
    Application.put_env(:bezgelor_world, :inert_steps_listed, true)
    on_exit(fn -> Application.delete_env(:bezgelor_world, :inert_steps_listed) end)
    refute ObjectiveRules.approach_unit?(@unit)
    assert ObjectiveRules.approach_radius(@unit) == nil
    # Jayna 16595 (Taken Away 6159), a listed approach unit.
    assert ObjectiveRules.approach_radius(16_595) == Unit.hit_radius(16_595) + 4.0
  end

  test "the switch takes the construction's wait out", %{id: id, zone: zone} do
    Application.put_env(:bezgelor_world, :construction_wait_steps, false)
    on_exit(fn -> Application.delete_env(:bezgelor_world, :construction_wait_steps) end)
    seed(id, [1, 1, 1, 1, 0])
    guid = enter(zone, connection(), id: id, position: @away, character: [level: 13])
    Instance.zone_entered(zone, guid, @northeastern_celestion)
    Process.sleep(6_500)
    assert objectives(id) == [1, 1, 1, 1, 0]
  end

  defp seed(id, progress),
    do:
      MemoryStore.save_quest(id, %{
        id: @quest,
        state: 1,
        flags: 2,
        objectives: progress,
        reset: nil
      })

  defp objectives(id),
    do: (id |> MemoryStore.dump() |> get_in([:quests, @quest]) || %{})[:objectives]
end
