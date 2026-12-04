defmodule BezgelorWorld.Scripts.QuestCinematics do
  @moduledoc """
  Cinematics a quest plays when it changes state: the quest's change to `state` (QuestState: 1 Accepted,
  3 Completed, 5 Mentioned) plays the recorded cinematic (`BezgelorWorld.Cinematic.Recorded`) to that player.
  Each pair is a recorded play where the cinematic started together with that change. Where a quest's
  completion and the next quest's acceptance came together, the completion is the trigger.
  """
  @cinematics %{
    # Defile intro
    {9200, 5} => "gc108_wx_27833",
    # Arkship bridge intro (novice, Dominion)
    {10_513, 1} => "gc289_w3460_50000",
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

  use BezgelorWorld.Script, quest: @cinematics |> Map.keys() |> Enum.map(&elem(&1, 0)) |> Enum.uniq()

  require Logger

  @doc "The recorded cinematic a quest's change to a state plays (`%{{quest_id, state} => name}`)."
  def cinematics, do: @cinematics

  @impl true
  def on_quest_state_change(%{guid: guid}, quest_id, new, _old, _ctx) do
    case Map.get(@cinematics, {quest_id, new}) do
      nil -> :ok
      name -> [{:cinematic, guid, {BezgelorWorld.Cinematic.Recorded, name}}]
    end
  end
end
