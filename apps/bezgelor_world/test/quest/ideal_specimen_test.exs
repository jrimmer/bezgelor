defmodule BezgelorWorld.Quest.IdealSpecimenTest do
  @moduledoc """
  The quests in the Luminai Hybridization Complex (Wilderrun; issue #3149), which nobody could reach before its pad led
  anywhere. "An Ideal Specimen" (7761): "Use the Incinerator to burn Contaminated Corpses" (QuestObjective 14296,
  ActivateEntity, count 8) names units with no activate spell, and no table grants the Incinerator (Spell4 69465), so the
  step stayed at 0/8, and "The Hybrid Synthesis" (7763), which asks for 7761, was out of reach.
  """
  use BezgelorWorld.ScriptCase, async: false

  import BezgelorWorld.CombatCase, only: [spawn_creature: 3]

  alias BezgelorData.Store
  alias BezgelorWorld.Quest.{Abilities, MemoryStore, QuestLog, ZoneAbilities}

  @quest 7761
  @burn 14_296
  @incinerator 69_465
  @corpses [58_953, 58_956, 58_957, 58_959]
  @archive 38_929
  @pattern 38_939
  @synthesis 7763
  @console 39_072

  setup do
    id = 87_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)
    {:ok, id: id}
  end

  test "the Incinerator is the step's quest ability while there are corpses to burn" do
    for corpse <- @corpses do
      {:ok, row} = Store.get_creature_full(corpse)
      assert row.spell4IdActivate00 == 0
    end

    assert ZoneAbilities.spell_for(@burn) == @incinerator
    assert ZoneAbilities.radius(@incinerator) == 15.0
    assert {@incinerator, @burn} in Abilities.wanted(log([0, 0, 0]))
    refute {@incinerator, @burn} in Abilities.wanted(log([8, 0, 0]))
  end

  test "the Incinerator burns the corpses around the player, each one once", %{id: id} do
    {world_id, 1} = zone = start_zone()

    for {corpse, n} <- Enum.with_index(@corpses),
        do:
          spawn_creature(world_id, {96.0 + 3.0 * n, 0.0, 104.0},
            creature_id: corpse,
            faction: 219
          )

    save(id, @quest, [0, 0, 0])

    guid =
      enter(zone, connection(), id: id, position: {100.0, 0.0, 100.0}, character: [level: 41])

    collect_packets(200)

    Instance.cast_objective_ability(zone, guid, %{
      spell4_id: @incinerator,
      target_id: 0,
      client_cast_id: 7
    })

    assert eventually(fn -> progress(id, @quest) == [4, 0, 0] end, 8_000),
           inspect(progress(id, @quest))

    # The channel goes on over nothing: a burnt corpse doesn't count again.
    collect_packets(6_000)
    assert progress(id, @quest) == [4, 0, 0]
  end

  test "the two archives and the console of the complex finish the quests", %{id: id} do
    zone =
      start_zone(
        world_id: 22,
        instance_id: 870_000 + System.unique_integer([:positive]),
        load_timeout: 120_000
      )

    save(id, @quest, [8, 0, 0])
    guid = use_beside(zone, id, @archive, 30_984)

    assert eventually(fn -> progress(id, @quest) == [8, 1, 0] end, 8_000),
           inspect(progress(id, @quest))

    {:ok, _} = Instance.leave(zone, guid)

    guid = use_beside(zone, id, @pattern, 30_985)

    assert eventually(fn -> progress(id, @quest) == [8, 1, 1] end, 8_000),
           inspect(progress(id, @quest))

    assert quest(id, @quest).state == 2
    {:ok, _} = Instance.leave(zone, guid)

    # "Use the Hybridization Console": the event it names (589) is in no client table, the marker stands in for it.
    save(id, @synthesis, [0])
    guid = join(zone, id, offset(place(31_048), 12.0))
    assert [_ | _] = creatures_of(zone, @console, place(31_048), 5.0)
    Instance.player_moved(zone, guid, place(31_048), nil)
    assert eventually(fn -> quest(id, @synthesis).state == 2 end, 5_000)
  end

  # -- helpers ----------------------------------------------------------------------------

  # Standing beside `creature` at its marker, and using it as the client does (its activate spell).
  defp use_beside(zone, id, creature, marker) do
    guid = join(zone, id, offset(place(marker), 1.5))
    assert [unit | _] = creatures_of(zone, creature, place(marker), 5.0)
    Instance.activate_unit(zone, guid, unit.entity.guid, :cast, 7)
    guid
  end

  defp join(zone, id, at) do
    guid =
      enter(zone, connection(),
        id: id,
        position: at,
        character: [level: 41, faction_id: 167],
        health: 1_000_000
      )

    collect_packets(300)
    guid
  end

  defp save(id, quest, objectives),
    do:
      MemoryStore.save_quest(id, %{
        id: quest,
        state: 1,
        flags: 2,
        objectives: objectives,
        reset: nil
      })

  defp log(objectives),
    do: QuestLog.new([%{id: @quest, state: 1, flags: 2, objectives: objectives, reset: nil}])

  defp quest(id, quest), do: get_in(MemoryStore.dump(id), [:quests, quest])
  defp progress(id, quest), do: quest(id, quest).objectives

  defp offset({x, y, z}, dz), do: {x, y, z + dz}

  defp place(id) do
    {:ok, l} = Store.get_world_location(id)
    {l.position0 / 1, l.position1 / 1, l.position2 / 1}
  end
end
