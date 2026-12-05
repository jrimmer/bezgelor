defmodule BezgelorWorld.Scripts.EldanStatue do
  @moduledoc """
  The Eldan Statue of the Northern Wilds (Creature2 37219, "Eldan Statue - Scientist Scan -
  NorthernWilds"), up a trail behind the Dominion camp of Bloodbloom Vale: a Scientist's raw scan of it
  (`Path.LoreScans`, its own scan info 497) gives the scanner the Eldan Infusion (49501, the info's
  buff), and the statue sends out its Eldan Power: Spell4 40380, "Eldan Power - Scientist - RawScan -
  Northern Wilds - Tier 1", a 4 s cast whose telegraph is a 9-unit circle on friendly units, giving
  them UnitProperty 35 and 36 x1.05 for 10 minutes. Nothing used it: the statue could not be scanned.

  A walkthrough video of the zone's Scientist missions shows the statue scanned and an area of
  friendly effect just in front of it; a Scientist scans it again to renew it.

  Designed (docs/design/designed-values.md, "The Eldan Statue"): that the statue casts 40380 at the
  scan (no table ties the spell to the scan info); the other worlds' statues of this creature are not
  lore targets (their zones' raw scan infos are not tied to them either).
  """
  use BezgelorWorld.Script, creature: [37_219]

  @power 40_380

  @doc "The statue's Eldan Power."
  def power, do: @power

  @impl true
  def on_activate(%{guid: player}, _unit, :scan, _ctx), do: [{:cast, :self, @power, player}]
  def on_activate(_player, _unit, _kind, _ctx), do: :ok
end
