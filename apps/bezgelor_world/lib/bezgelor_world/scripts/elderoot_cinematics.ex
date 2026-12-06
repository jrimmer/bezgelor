defmodule BezgelorWorld.Scripts.ElderootCinematics do
  @moduledoc """
  Elderoot's story in Everstar Grove: the step that wakes him and the step that ends him each play
  their cinematic to the player who does it.

    * "Waking Elderoot" (6302): using the Espernetic Interface (Creature2 28080, objective 9675)
      achieves the quest; Elderoot wakes up (`BezgelorWorld.Cinematic.ElderootAwakens`, GC036).
    * "Everything You Ever Wanted to Know" (8784): listening to Elderoot (objective 15740) achieves
      it; the Dominion destroys him (`BezgelorWorld.Cinematic.ElderootBurns`, GC037).

  Each plays when its quest goes from Accepted to Achieved, so a quest completed or reset by other
  means does not replay it. The NexusForever server these cinematics come from credits the step once
  the cinematic has ended instead; here the step is done when the player does it, as for every other
  step, and the cinematic follows (it hides the world's units while it plays).
  """
  use BezgelorWorld.Script, quest: [6302, 8784]

  @accepted 1
  @achieved 2

  @impl true
  def on_quest_state_change(%{guid: guid}, quest_id, @achieved, @accepted, _ctx),
    do: [{:cinematic, guid, cinematic(quest_id)}]

  def on_quest_state_change(_player, _quest_id, _new, _old, _ctx), do: :ok

  @doc "The cinematic a quest's step plays."
  def cinematic(6302), do: BezgelorWorld.Cinematic.ElderootAwakens
  def cinematic(8784), do: BezgelorWorld.Cinematic.ElderootBurns
end
