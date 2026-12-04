defmodule BezgelorWorld.Scripts.ExplorerTrailblazingFlags do
  @moduledoc """
  Only Explorers see the Explorer Trailblazing flags (Creature2 47945, `Scripts.ExplorerTrailblazing`):
  "only players with the Explorer path active can see or activate these" (a walkthrough video of the
  Everstar Grove's Explorer missions). Their Creature2 row has no visibility prerequisite, so the
  client shows them to every player the server sends them to; a player of another path who enters a
  world with flags has them taken out of view.

  Designed (docs/design/designed-values.md, "Explorer Trailblazing flags"): the check is made when the
  player enters the world, so a player who changes path there sees the flags as their old path did
  until they next enter it.
  """
  use BezgelorWorld.Script, map: [22, 51, 990, 1061]

  @flag 47_945
  @explorer 3

  @doc "The worlds whose captures have flags."
  def worlds, do: [22, 51, 990, 1061]

  @impl true
  def on_add_to_map(%{type: :player, guid: guid} = player, _ctx) do
    if Map.get(player, :path) == @explorer,
      do: :ok,
      else: [{:hide_from, guid, {:creature_id, @flag}}]
  end

  def on_add_to_map(_entity, _ctx), do: :ok
end
