defmodule BezgelorWorld.Scripts.PowerByProxy do
  @moduledoc """
  Power by Proxy (world 2967, `power-by-proxy.json`) for Exiles (9086) and Dominion (9089): Drusera's safe
  place, which her portal in Thayd (Creature2 56259) and Illium (56258) leads into.

  The client's event "Revelations of Power" (512) is the chapter's list of steps. It runs once for the whole
  instance: a group shares it, and the first player with the open quest who comes in starts it.

  The quest's last step, "Learn more about Drusera" (QuestObjective 16420, 16426), is an ActivateEntity with no
  unit, whose direction leads to a place 500 m wide (WorldLocation2 48762) that the arrival stands in. Read as
  a place it would be done on arrival, so this script owns both objectives and no general rule does them.

  The map has no zone file the server could work the player's WorldZone out from
  (`BezgelorData.ZoneMap.available?/1`), so arriving counts as entering WorldZone 2894, the `data` of "Enter
  Drusera's portal" (16419, 16425), as in the Dust Stalker (`BezgelorWorld.Scripts.DustStalker`).
  """
  use BezgelorWorld.Script, map: 2967, kind: :instanced_map, objectives: [16_420, 16_426]

  alias BezgelorWorld.Quest.QuestLog
  alias BezgelorWorld.Script.Context

  @quests [9086, 9089]
  @event 512
  @enter_zone 17
  @zone 2894

  @impl true
  def on_add_to_map(%{type: :player, guid: guid}, ctx),
    do: [{:quest_objective, guid, @enter_zone, @zone, 1} | start(ctx, guid)]

  def on_add_to_map(_entity, _ctx), do: :ok

  # (An event that runs already is left as it is: a relog, a second member.)
  defp start(ctx, guid) do
    accepted = QuestLog.state(:accepted)

    if Enum.any?(@quests, &(Context.quest_state(ctx, guid, &1) == accepted)),
      do: [{:public_event, :start, @event}],
      else: []
  end
end
