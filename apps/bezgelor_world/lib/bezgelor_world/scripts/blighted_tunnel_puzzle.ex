defmodule BezgelorWorld.Scripts.BlightedTunnelPuzzle do
  @moduledoc """
  The Scientist puzzle of the Everstar Grove's Blighted Tunnel (world 990, area 1416) and the door
  it opens. All of its units are in the captured data, and nothing used them: the three panels
  did nothing, achievement 5269 "Scientific Theory" ("You activated the panels in the Blighted
  Tunnel") was never awarded, and the Barkblight Scientist Door stayed shut.

  The units (Creature2 descriptions "... - Everstar Grove - Scientist Puzzle"):

    * the Exo-Lab Security Panels, left 52888, center 52889 and right 52890 (activate spell 1817,
      2 s). A panel is drawn lit for a player under its spell: priority prerequisites 5685-5687
      are "under Spell4 27233 / 27234 / 27235". The panels are active only for a Scientist
      (prerequisite 28979: path 2) who has achievement 5282 (the puzzle started) and not 5269;
    * the Outer and Inner Eldan Security Panels (59084, 59085; activate spell 49876 "Opening
      Door"). The outer one is drawn active for a player who has 5269 or the three panels lit
      (prerequisite 28980); the inner one, behind the door, for everyone;
    * the Barkblight Scientist Door (59086, a door, entity type 4), now spawned shut
      (`Zone.Creatures`' scripted doors).

  This map script: using a panel switches it and the panels next to it for the Scientist who used
  it (the panel spells, cast or taken off); with all three lit they stay lit and 5269 is awarded
  (`{:award, player, id}`). Using either security panel opens the door; it shuts again after
  `open_ms/0`. `Scripts.BlightedTunnelControl` starts the puzzle (5282).

  Designed (docs/design/designed-values.md, "The Blighted Tunnel puzzle"): the switching rule (a
  panel and its neighbours, from all three dark) is a guess that makes the center panel the one-use
  solution a walkthrough video of the zone's Scientist missions shows; the door stays open
  15 s (the length of "Opening Door"). Logs `[BlightedTunnel]`.
  """
  use BezgelorWorld.Script, map: [990]

  require Logger

  alias BezgelorWorld.Script.Context

  @panels [52_888, 52_889, 52_890]
  @panel_spells [27_233, 27_234, 27_235]
  @outer_control 59_084
  @inner_control 59_085
  @door 59_086
  @solved 5269
  @scientist 2
  @open_ms 15_000

  @doc "The three panels, left to right."
  def panels, do: @panels

  @doc "The spell that draws each panel lit, left to right."
  def panel_spells, do: @panel_spells

  @doc "How long the door stays open (ms)."
  def open_ms, do: @open_ms

  @doc "The achievement the solved puzzle awards."
  def solved_achievement, do: @solved

  @doc "The lit panels after using panel `index` (0-2): it and its neighbours switch."
  def switch(lit, index) do
    lit
    |> Enum.with_index()
    |> Enum.map(fn {on?, i} -> if abs(i - index) <= 1, do: not on?, else: on? end)
  end

  @impl true
  def on_load(_ctx), do: {[], %{lit: %{}, opened: 0}}

  @impl true
  def on_activate(%{path: @scientist, guid: guid} = player, %{creature_id: cid}, _kind, ctx)
      when cid in @panels do
    s = Context.state(ctx)
    before = Map.get(s.lit, guid, [false, false, false])
    lit = switch(before, Enum.find_index(@panels, &(&1 == cid)))

    shown =
      for {{was, now}, spell} <- Enum.zip(Enum.zip(before, lit), @panel_spells), was != now do
        if now, do: {:apply_aura, guid, spell}, else: {:remove_aura, guid, spell}
      end

    if Enum.all?(lit) do
      Logger.info("[BlightedTunnel] #{Map.get(player, :name)} solves the panels")
      {shown ++ [{:award, guid, @solved}], %{s | lit: Map.delete(s.lit, guid)}}
    else
      {shown, %{s | lit: Map.put(s.lit, guid, lit)}}
    end
  end

  def on_activate(player, %{creature_id: cid}, _kind, ctx)
      when cid in [@outer_control, @inner_control] do
    s = Context.state(ctx)
    opened = s.opened + 1

    Logger.info("[BlightedTunnel] #{Map.get(player, :name)} opens the Barkblight Scientist Door")

    {[{:door, {:creature_id, @door}, :open}, {:timer, :close, @open_ms, opened}],
     %{s | opened: opened}}
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  # Only the latest opening shuts the door: an earlier timer finds a newer one and does nothing.
  @impl true
  def on_timer(:close, opened, ctx) do
    if Context.state(ctx).opened == opened,
      do: [{:door, {:creature_id, @door}, :close}],
      else: :ok
  end

  def on_timer(_name, _data, _ctx), do: :ok

  @impl true
  def on_remove_from_map(%{guid: guid}, ctx) do
    s = Context.state(ctx)
    if Map.has_key?(s.lit, guid), do: {[], %{s | lit: Map.delete(s.lit, guid)}}, else: :ok
  end

  def on_remove_from_map(_entity, _ctx), do: :ok
end
