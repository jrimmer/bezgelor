defmodule BezgelorWorld.Scripts.BlightedTunnelControl do
  @moduledoc """
  The Outer Eldan Security Panel of the Everstar Grove's Blighted Tunnel (Creature2 59084): it
  starts the Scientist puzzle of `BezgelorWorld.Scripts.BlightedTunnelPuzzle` for a Scientist.

  The puzzle's three panels are active for a Scientist only once they have achievement 5282
  ("Door Control Panel - Scientist Puzzle", type 12, hidden; prerequisite 28979 of the panels),
  which nothing awarded. On retail the Scientist scans this control to start the puzzle (a
  walkthrough video of the zone's Scientist missions). Here a Scientist who comes within
  `start_range/0` of it starts it: the control is drawn inactive until the puzzle is solved, so it
  cannot be selected, and nothing names it a scan target. Designed
  (docs/design/designed-values.md, "The Blighted Tunnel puzzle").
  """
  use BezgelorWorld.Script, creature: [59_084], range: 10.0

  @started 5282
  @scientist 2

  @doc "How close a Scientist comes to the control to start the puzzle (units)."
  def start_range, do: 10.0

  @doc "The achievement that makes the panels active."
  def started_achievement, do: @started

  @impl true
  def on_enter_range(%{path: @scientist, guid: guid}, _ctx), do: [{:award, guid, @started}]
  def on_enter_range(_player, _ctx), do: :ok
end
