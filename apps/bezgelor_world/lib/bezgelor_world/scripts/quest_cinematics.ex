defmodule BezgelorWorld.Scripts.QuestCinematics do
  @moduledoc """
  Cinematics a quest plays when it changes state, or when one of its objectives reaches a progress: the quest's change to `state` (QuestState: 1 Accepted,
  3 Completed, 5 Mentioned) plays the recorded cinematic (`BezgelorWorld.Cinematic.Recorded`) to that player.
  Each pair is a recorded play where the cinematic started together with that change. Where a quest's
  completion and the next quest's acceptance came together, the completion is the trigger.
  """
  @cinematics %{
    # Defile intro
    {9200, 5} => "gc108_wx_27833",
    # Novice Dominion combat
    {10_532, 3} => "gc290_gc295_w3460_10000",
    # Novice Exile questing
    {10_527, 3} => "gc296_w3460_10000",
    # The Skull's Eye
    {3766, 1} => "cin0_w51_14333",
    # Augmentation victim
    {4989, 3} => "gc017_gc018_w51_14000",
    # Beam cannon
    {4829, 1} => "gc060_w51_8600",
    # Elderoot
    {8784, 1} => "gc036_gc037_w990_37000",
    # Deradune arrival
    {9046, 5} => "gc030_w22_26110",
    # The Elder Cube (Levian Bay)
    {8826, 1} => "gc031_w1387_50766"
  }

  # An objective of a quest reaching a progress plays a cinematic (`%{{quest_id, index} => {progress, name}}`): the
  # recorded play started together with that objective update. The progress is the objective's count of done steps.
  @objective_cinematics %{
    {10_526, 0} => {1, "gc292_w3460_24200"},
    {10_541, 1} => {1, "gc291_w3460_10000"},
    {9838, 0} => {1, "gc136_w3180_27200"},
    {4829, 2} => {1, "gc018_w51_24399"},
    # a checklist of three: all three done
    {5573, 1} => {3, "gc007_w870_14500"},
    {6302, 0} => {1, "gc036_w990_20000"},
    {3673, 3} => {1, "gc174_w426_89333"},
    {3963, 0} => {1, "cin0_w426_26433"},
    {10_530, 1} => {1, "gc071_w3460_20600"},
    {10_525, 0} => {1, "gc297_w3460_24200"},
    {10_520, 4} => {1, "gc298_w3460_63000"},
    {5868, 0} => {1, "gc030_w1387_28367"},
    {6805, 1} => {1, "gc068_w51_39000"},
    {5594, 2} => {1, "gc009_w870_28000"},
    {5866, 1} => {1, "cin0_w1387_15000"},
    {6882, 2} => {1, "gc065_w22_59967"},
    {6797, 0} => {1, "cin0_w51_8000"},
    {10_419, 0} => {1, "gc242_w3335_79800"},
    {6986, 0} => {1, "gc070_w51_21700"},
    {4784, 1} => {1, "gc267_w51_45000"},
    {10_112, 0} => {1, "gc247_w3404_28200"},
    {10_132, 0} => {1, "gc176_w2183_32033"}
  }

  use BezgelorWorld.Script,
    quest:
      (Map.keys(@cinematics) ++ Map.keys(@objective_cinematics)) |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

  require Logger

  @doc "The recorded cinematic a quest's change to a state plays (`%{{quest_id, state} => name}`)."
  def cinematics, do: @cinematics

  @doc "The recorded cinematic an objective's progress plays (`%{{quest_id, index} => {progress, name}}`)."
  def objective_cinematics, do: @objective_cinematics

  @impl true
  def on_objective_update(%{guid: guid}, quest_id, index, progress, _ctx) do
    case Map.get(@objective_cinematics, {quest_id, index}) do
      {^progress, name} -> [{:cinematic, guid, {BezgelorWorld.Cinematic.Recorded, name}}]
      _ -> :ok
    end
  end

  @impl true
  def on_quest_state_change(%{guid: guid}, quest_id, new, _old, _ctx) do
    case Map.get(@cinematics, {quest_id, new}) do
      nil -> :ok
      name -> [{:cinematic, guid, {BezgelorWorld.Cinematic.Recorded, name}}]
    end
  end
end
