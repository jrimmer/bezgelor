defmodule BezgelorWorld.Scripts.NorthernWildsEmpoweredTower do
  @moduledoc """
  "Empowered Tower" (quest 3486, Northern Wilds): completing it plays the tower's power-up cinematic
  (`BezgelorWorld.Cinematic.NorthernWildsEmpoweredTower`) to the player, as on a recorded completion where
  the cinematic started with the quest's change to Completed.
  """
  use BezgelorWorld.Script, quest: 3486

  @completed 3

  @impl true
  def on_quest_state_change(%{guid: guid}, 3486, @completed, _old, _ctx),
    do: [{:cinematic, guid, BezgelorWorld.Cinematic.NorthernWildsEmpoweredTower}]

  def on_quest_state_change(_player, _quest_id, _new, _old, _ctx), do: :ok
end
