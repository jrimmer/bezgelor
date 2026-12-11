defmodule BezgelorWorld.Progress.XenoEvilTest do
  @moduledoc """
  Achievement 3475 "Xeno Evil" ("Retrieve the Coldburrow Xenobreeder's head", Achievement type 9,
  zone 35): its one checklist row is the item Xenobreeder's Head (6954), which the Coldburrow
  Xenobreeder (Creature2 36884) drops. Type 9 is script-driven, so nothing awarded it (a community tester,
  2026-12-11: "das achievement wird grad auch nicht verteilt").
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Progress.{Achievements, Engine, ScriptedAwards}
  alias BezgelorWorld.Quest.QuestLog

  @now ~U[2026-12-11 12:00:00Z]
  @head 6_954

  defp state do
    Engine.new(
      1,
      "Tester",
      %{level: 6, race: 1, class: 1, faction_id: 167, active_path: 0, world_id: 426},
      %{achievements: [], titles: [], active_title: 0, reputations: %{}}
    )
  end

  defp handle(state, event), do: Engine.handle(state, event, @now)

  test "the achievement is the head's, of a type nothing in the event stream completes" do
    assert {:ok, %{achievementTypeId: 9}} = BezgelorData.Store.get_achievement(3475)
  end

  test "looting the head awards it, once" do
    {s, effects} = handle(state(), {:loot, @head, 1, 2})
    assert Achievements.completed?(s.achievements, 3475)
    assert Enum.any?(effects, &match?({:save_achievements, _}, &1))

    {_, again} = handle(s, {:loot, @head, 1, 2})
    refute Enum.any?(again, &match?({:save_achievements, [%{achievement_id: 3475}]}, &1))
  end

  test "other loot awards nothing" do
    {s, _} = handle(state(), {:loot, 1, 1, 1})
    refute Achievements.completed?(s.achievements, 3475)
    assert ScriptedAwards.for_loot(1) == []
  end

  test "a character holding Off with Her Head! (3783) has it" do
    log = QuestLog.new([%{id: 3783, state: QuestLog.state(:accepted)}])
    assert 3475 in ScriptedAwards.for_quest_log(log)
  end
end
