defmodule BezgelorWorld.Quest.ShowAndTellTest do
  @moduledoc """
  "Show and Tell" (4766, issue #925): the illusions' bar and the airman's fear (objective 6583), and the
  buzzbing's return to Mesmer Radu (7525), which retail's script ran (`BezgelorWorld.Scripts.ShowAndTell`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Scripts.ShowAndTell

  @quest 4766
  # Where report 2270 stood, 4 m from Mesmer Radu (22274) and 15 m from the airman (17621).
  @at_radu {4556.1, -856.6, -2269.6}
  # Beside the airman's cage.
  @at_airman {4553.4, -857.8, -2257.0}
  # A step further into Radu's camp.
  @in_camp {4555.0, -856.6, -2268.0}
  # On the road to the east gate, 60 m from the camp.
  @away {4615.0, -850.0, -2270.0}

  setup do
    id = 77_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    zone =
      start_zone(
        world_id: 51,
        instance_id: 848_000 + System.unique_integer([:positive]),
        scripts: [
          {:creature, [22_274], ShowAndTell.Radu, nil},
          {:creature, [17_621], ShowAndTell.Airman, nil},
          {:spell, [26_718, 26_719, 26_720, 26_721], ShowAndTell.Threats, nil}
        ]
      )

    {:ok, id: id, zone: zone}
  end

  test "talking to Radu gives the illusions; a buzzbing by the airman does the step, another threat nothing",
       %{id: id, zone: zone} do
    seed(id, [0, 0, 0, 0, 0])
    guid = enter(zone, connection(), id: id, position: @at_radu, character: [level: 14])
    [radu] = creatures_of(zone, 22_274, @at_radu, 20.0)

    Instance.entity_interact(zone, guid, radu.entity.guid)
    assert eventually(fn -> objectives(id) == [1, 0, 0, 0, 0] end, 3_000), inspect(objectives(id))
    # (after the zone's own packets at entry, each read by the client oracle when it is there)
    assert await_packet(:server_show_action_bar, 10_000)

    Instance.player_moved(zone, guid, @at_airman, nil)
    Instance.cast_spell(zone, guid, %{spell4_id: 26_719, target_id: guid, client_cast_id: 2})
    Process.sleep(500)
    assert objectives(id) == [1, 0, 0, 0, 0]

    Instance.cast_spell(zone, guid, %{spell4_id: 26_720, target_id: guid, client_cast_id: 3})
    assert eventually(fn -> objectives(id) == [1, 1, 0, 0, 0] end, 3_000), inspect(objectives(id))
  end

  test "coming back to Radu with the buzzbing captured returns it, and a step in his camp finishes the quest",
       %{id: id, zone: zone} do
    seed(id, [1, 1, 1, 0, 0])
    guid = enter(zone, connection(), id: id, position: @away, character: [level: 14])
    Instance.player_moved(zone, guid, @away, nil)
    Process.sleep(500)
    assert objectives(id) == [1, 1, 1, 0, 0]

    Instance.player_moved(zone, guid, @at_radu, nil)
    assert eventually(fn -> objectives(id) == [1, 1, 1, 1, 0] end, 3_000), inspect(objectives(id))

    # "Listen to Radu" (7551) is done at his camp's marker, on the next step there.
    Instance.player_moved(zone, guid, @in_camp, nil)
    assert eventually(fn -> objectives(id) == [1, 1, 1, 1, 1] end, 3_000), inspect(objectives(id))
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
