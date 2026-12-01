defmodule BezgelorWorld.Tutorial.NpeRefillTest do
  @moduledoc """
  The last step of The Face of the Enemy in the Exile lane (10518, "Kill the Virtual Legionnaires",
  objective 21290, three of them): the group is spawned once, when the instance is first entered, and
  script spawns do not respawn. A Legionnaire killed before the step counts left the step at 2/3 for good
  (player reports 92, 125, 146). The tutorial script now spawns the missing ones again while the step is
  open, and not once it is done or while a kill is only a tick from being credited.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Script.{Encounter, EncounterSpec}
  alias BezgelorWorld.Scripts.TutorialMap

  @legionnaire 73_492
  @quest 10_518
  @spot {-130.0, -860.0, 560.0}

  setup context do
    id = 63_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    for q <- [10_513, 10_527, 10_529],
        do: MemoryStore.save_quest(id, %{id: q, state: 3, flags: 0, objectives: [], reset: nil})

    # The first five steps done, the last (21290, three Legionnaires) open.
    kills = if context[:kill_done], do: 3, else: 0

    MemoryStore.save_quest(id, %{
      id: @quest,
      state: 1,
      flags: 0,
      objectives: [5, 1, 1, 1, 2, kills],
      reset: nil
    })

    zone =
      start_zone(
        world_id: 3460,
        instance_id: 730_000 + System.unique_integer([:positive]),
        scripts: [{:map, :all, TutorialMap, nil} | bindings()]
      )

    guid =
      enter(zone, connection(),
        id: id,
        position: @spot,
        character: [faction_id: 167, race: 1, class: 1, level: 2],
        health: 100_000,
        luck: false
      )

    {:ok, id: id, zone: zone, guid: guid}
  end

  defp bindings do
    for {_source, spec} <- EncounterSpec.load_instance_encounters(),
        spec.creature_id == @legionnaire,
        do: {:creature, [spec.creature_id], Encounter, spec}
  end

  defp alive(zone) do
    zone
    |> creatures_of(@legionnaire, @spot, 200.0)
    |> Enum.filter(&(&1.entity.health > 0 and &1.ai.state != :dead))
  end

  # Gone without a credit: the zone's own kill path would count it, which is not what a stray death is.
  defp remove(zone, guid) do
    :ok =
      Instance.update_creature(zone, guid, fn c ->
        %{c | entity: %{c.entity | health: 0}, ai: %{c.ai | state: :dead}}
      end)
  end

  test "a Legionnaire lost before the step counts is spawned again; the group is three again", %{
    zone: zone
  } do
    assert eventually(fn -> length(alive(zone)) == 3 end, 3_000), "the group did not spawn"
    [one | _] = alive(zone)
    remove(zone, one.entity.guid)
    assert length(alive(zone)) == 2

    assert eventually(fn -> length(alive(zone)) == 3 end, 8_000),
           "the group stayed at #{length(alive(zone))}"
  end

  test "all three lost: all three come back, one at each spawn point", %{zone: zone} do
    assert eventually(fn -> length(alive(zone)) == 3 end, 3_000)
    for c <- alive(zone), do: remove(zone, c.entity.guid)

    assert eventually(fn -> length(alive(zone)) == 3 end, 8_000),
           "the group stayed at #{length(alive(zone))}"

    spots = for c <- alive(zone), do: c.spawn_position || c.entity.position
    assert length(Enum.uniq(spots)) == 3
  end

  @tag kill_done: true
  test "once the kill is done nothing is spawned again", %{zone: zone} do
    assert eventually(fn -> length(alive(zone)) == 3 end, 3_000)
    [one | _] = alive(zone)
    remove(zone, one.entity.guid)

    Process.sleep(5_000)
    assert length(alive(zone)) == 2
  end
end
