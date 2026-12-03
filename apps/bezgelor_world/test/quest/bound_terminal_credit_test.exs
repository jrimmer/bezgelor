defmodule BezgelorWorld.Quest.BoundTerminalCreditTest do
  @moduledoc """
  A step that asks the player to use a Transmat Terminal is done by binding there
  (`BezgelorWorld.Handler.BindHandler`). A player bound at that terminal already gets the step as
  soon as it can progress (`PlayerQuests.credit_bound_terminal/1`, through every change of the log):

    * bound before the quest was taken (report 701, Touring Woodhaven);
    * bound while the step still waited on the sequential steps before it, when the bind's own
      credit was refused.

  Real client data:

    * "Bloodfire Village Amenities" (9875, Dominion): objectives 18861, 18911, 18908, 18909 and
      18910; 18910 ("Select the Bloodfire Village Transmat Terminal", ActivateEntity, TargetGroup
      8393) is sequential, behind 18908 and 18909. Its terminal, creature 10817, is bind point 8.
    * "Touring Woodhaven" (9087, Exile): objective 16461 (index 4, sequential, TargetGroup 8177)
      on terminal 31058, bind point 43.
    * Gallow's terminal (10483) is bind point 6: binding there does nothing for either quest.
  """
  use BezgelorDb.DataCase

  alias BezgelorWorld.Quest.{MemoryStore, QuestLog}
  alias BezgelorWorld.Zone.PlayerQuests

  @bloodfire_tour 9875
  @woodhaven_tour 9087
  @bloodfire 8
  @woodhaven 43
  @gallow 6

  setup do
    {_account, character} =
      account_with_character(%{name: "Bound#{System.unique_integer([:positive])}"})

    MemoryStore.reset(character.id)
    on_exit(fn -> MemoryStore.reset(character.id) end)

    {:ok, character: character}
  end

  defp seed(character, quest_id, objectives),
    do:
      MemoryStore.save_quest(character.id, %{
        id: quest_id,
        state: 1,
        flags: 2,
        objectives: objectives,
        reset: nil
      })

  defp info(character, bind_point_id, faction) do
    %{
      character: %{
        id: character.id,
        level: 8,
        race: 1,
        class: 1,
        faction_id: faction,
        bind_point_id: bind_point_id
      },
      quests: QuestLog.new(MemoryStore.load(character.id))
    }
  end

  defp quest(info, quest_id), do: Map.fetch!(info.quests.quests, quest_id)

  defp stored(character, quest_id),
    do: get_in(MemoryStore.dump(character.id), [:quests, quest_id])

  # Any change of the log runs the credit, and so does entering a zone instance (a login): what a
  # stuck player does first.
  defp enter_zone(info, world_id, zone_id), do: PlayerQuests.zone_entered(info, world_id, zone_id)

  test "a player bound at the terminal already gets the step at the next login", %{
    character: character
  } do
    seed(character, @bloodfire_tour, [1, 1, 1, 1, 0])

    {info, _out} = character |> info(@bloodfire, 166) |> PlayerQuests.entered()

    # The step was the last one: the quest is ready to hand in, and stored so.
    assert %{state: 2, objectives: [1, 1, 1, 1, 1]} = quest(info, @bloodfire_tour)
    assert %{state: 2, objectives: [1, 1, 1, 1, 1]} = stored(character, @bloodfire_tour)
  end

  test "the Woodhaven tour's terminal step counts for a player bound in Woodhaven", %{
    character: character
  } do
    seed(character, @woodhaven_tour, [1, 1, 1, 1, 0, 1])

    {info, _out} = character |> info(@woodhaven, 167) |> enter_zone(51, 1557)

    assert %{state: 2, objectives: [1, 1, 1, 1, 1, 1]} = quest(info, @woodhaven_tour)
  end

  test "the step waits for the steps before it, then counts when they are done", %{
    character: character
  } do
    # Bound while the mailbox step (index 2) was still open.
    seed(character, @bloodfire_tour, [1, 1, 0, 1, 0])
    info = info(character, @bloodfire, 166)

    {info, _out} = enter_zone(info, 22, 1215)
    assert %{state: 1, objectives: [1, 1, 0, 1, 0]} = quest(info, @bloodfire_tour)

    # The mailbox step is done: the terminal step follows at once.
    {info, _out} = PlayerQuests.objective_advanced(info, @bloodfire_tour, 2, 1)
    assert %{state: 2, objectives: [1, 1, 1, 1, 1]} = quest(info, @bloodfire_tour)
    assert %{state: 2, objectives: [1, 1, 1, 1, 1]} = stored(character, @bloodfire_tour)
  end

  test "binding later (bound/2) gives the step once it is open", %{character: character} do
    seed(character, @bloodfire_tour, [1, 1, 0, 1, 0])
    info = info(character, 0, 166)

    # The bind itself: the step is not open yet, so nothing counts.
    {info, _out} = PlayerQuests.bound(info, @bloodfire)
    assert info.character.bind_point_id == @bloodfire
    assert %{objectives: [1, 1, 0, 1, 0]} = quest(info, @bloodfire_tour)

    {info, _out} = PlayerQuests.objective_advanced(info, @bloodfire_tour, 2, 1)
    assert %{state: 2, objectives: [1, 1, 1, 1, 1]} = quest(info, @bloodfire_tour)
  end

  test "a player bound elsewhere, or nowhere, gets nothing", %{character: character} do
    seed(character, @bloodfire_tour, [1, 1, 1, 1, 0])

    for bind_point_id <- [@gallow, @woodhaven, 0, nil] do
      {info, out} = character |> info(bind_point_id, 166) |> enter_zone(22, 1215)
      assert %{state: 1, objectives: [1, 1, 1, 1, 0]} = quest(info, @bloodfire_tour)
      refute Enum.any?(out, fn {_to, opcode, _} -> opcode == :server_quest_objective_update end)
    end
  end
end
