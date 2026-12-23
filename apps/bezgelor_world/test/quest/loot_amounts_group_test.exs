defmodule BezgelorWorld.Quest.LootAmountsGroupTest do
  @moduledoc """
  A group member's kill gives every member with the quest the creature's amount
  (`BezgelorWorld.Quest.LootAmounts`), in a running zone: a Sandwisp Creeper's 6 Spider Legs for
  "Deep-Fry Everything" (7205, GitHub #2763).
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase, only: [spawn_creature: 3]

  import BezgelorWorld.ScriptCase,
    only: [connection: 0, enter: 3, script_errors: 1, start_zone: 0]

  alias BezgelorWorld.Group.Manager, as: Groups
  alias BezgelorWorld.Quest.{Info, MemoryStore}
  alias BezgelorWorld.Zone.Instance

  @quest 7205
  @legs 13_245
  @creeper 61_772
  @at {0.0, 0.0, 0.0}

  defp member!(zone, name) do
    account = create_account(name)
    character = create_character!(account.id, %{level: 41})
    on_exit(fn -> MemoryStore.reset(character.id) end)

    {:ok, info} = Info.get(@quest)

    objectives =
      for o <- info.objectives, do: if(o.id in [@legs, 13_246], do: 0, else: Info.max_progress(o))

    MemoryStore.save_quest(character.id, %{id: @quest, state: 1, flags: 0, objectives: objectives})

    guid = enter(zone, connection(), id: character.id, position: @at, character: %{level: 41})

    Groups.player_online(character.id, %{
      name: character.name,
      faction: 167,
      race: 1,
      class: 1,
      sex: 0,
      level: 41,
      path: 0,
      guid: guid,
      connection: self(),
      world_id: elem(zone, 0),
      world_zone_id: 0,
      instance_id: elem(zone, 1),
      position: @at,
      health: 1000,
      health_max: 1000
    })

    Groups.sync()
    %{id: character.id, guid: guid, name: character.name}
  end

  defp legs(character_id) do
    {:ok, info} = Info.get(@quest)
    index = Enum.find_index(info.objectives, &(&1.id == @legs))
    Enum.at(MemoryStore.dump(character_id).quests[@quest].objectives, index)
  end

  test "both members get a Creeper's six legs for one kill, a player outside the group none" do
    zone = {world, _} = start_zone()

    [killer, mate, stranger] =
      for name <- ["legskiller", "legsmate", "legsother"], do: member!(zone, name)

    Groups.request(:invite, [killer.id, mate.name, System.monotonic_time(:millisecond)])
    Groups.sync()
    Groups.request(:invite_response, [mate.id, Groups.group_id(killer.id), true])
    Groups.sync()

    on_exit(fn ->
      Groups.request(:leave, [killer.id, Groups.group_id(killer.id) || 0, true])
      Groups.sync()
      for %{id: id} <- [killer, mate, stranger], do: Groups.player_offline(id)
    end)

    assert Enum.sort(Groups.members(killer.id)) == Enum.sort([killer.id, mate.id])

    foe = spawn_creature(world, @at, creature_id: @creeper, health: 10, level: 41)
    {:ok, :killed, _} = Instance.damage_creature(zone, foe, killer.guid, 100)

    assert {legs(killer.id), legs(mate.id), legs(stranger.id)} == {6, 6, 0}
    assert script_errors(zone) == []
  end
end
