defmodule BezgelorWorld.Scripts.PanelPuzzle do
  @moduledoc """
  The rule of the Eldan three-panel Scientist puzzles (the Everstar Grove's Blighted Tunnel,
  `Scripts.BlightedTunnelPuzzle`; the Northern Wilds' Exo-Lab 729, `Scripts.ExoLab729Puzzle`).

  The client draws each panel lit for a player under its spell: the panels' priority
  prerequisites 5685, 5686 and 5687 are "under Spell4 27233 / 27234 / 27235" (Fluff spells with no
  duration), in both zones. Using a panel switches it and the panels next to it (designed:
  docs/design/designed-values.md, "The Blighted Tunnel puzzle"); the puzzle is solved when all
  three are lit.
  """

  @panel_spells [27_233, 27_234, 27_235]

  @doc "The spell that draws each panel lit, left to right."
  def panel_spells, do: @panel_spells

  @doc "The lit panels after using panel `index` (0-2): it and its neighbours switch."
  def switch(lit, index) do
    lit
    |> Enum.with_index()
    |> Enum.map(fn {on?, i} -> if abs(i - index) <= 1, do: not on?, else: on? end)
  end

  @doc "Solved: the three panels lit."
  def solved?(lit), do: Enum.all?(lit)

  @doc "The actions that turn what `player` sees from `before` to `lit` (the panel spells)."
  def show(player, before, lit) do
    for {{was, now}, spell} <- Enum.zip(Enum.zip(before, lit), @panel_spells), was != now do
      if now, do: {:apply_aura, player, spell}, else: {:remove_aura, player, spell}
    end
  end
end
