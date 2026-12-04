defmodule BezgelorWorld.Scripts.ExoLab729Puzzle do
  @moduledoc """
  The Scientist puzzle of the Northern Wilds' Exo-Lab 729 (world 426, WorldZone 729) and the door
  it opens: the same puzzle as the Everstar Grove's Blighted Tunnel (`Scripts.PanelPuzzle`), with
  this zone's units and achievement 1249 "Scientific Theory" ("You activated the panels within
  Exo-Lab 729", type 12), which nothing awarded.

  The units:

    * the Exo-Lab Security Panels, left 18662, center 18669, right 18670 (activate spell 1817,
      2 s), not in the capture: placed on the lab's three crystal consoles (`designed_scenery.json`).
      They are active for a Scientist without 1249 (prerequisite 8587) and drawn lit under the
      panel spells, as in the Everstar Grove;
    * the Outer and Inner Eldan Security Panels (18677, 18678; activate spell 49876 "Opening
      Door"). The outer one is drawn active for a player who has 1249 or the three panels lit
      (prerequisite 8585);
    * the NWilds Exo-Lab Scientist Door (18671, a door), now spawned shut (`Zone.Creatures`'
      scripted doors). Behind it: a datacube, a wall to scan and an Eldan Information Construct.

  A walkthrough video of the zone's Scientist missions: only the middle panel is lit at first,
  "interact with it and you'll see the pattern change, you need to light all three panels at once
  to open the door"; the run shown uses the middle, right, left and middle panels. So a Scientist
  without 1249 who enters the lab (`on_enter_zone`, WorldZone 729) sees the middle panel lit; the
  panels switch by the shared rule (from that start, middle, right, left, middle lights all three);
  three lit award 1249 and stay lit. Either security panel opens the door, which shuts after
  `open_ms/0` (the length of "Opening Door").

  Designed (docs/design/designed-values.md, "Exo-Lab 729"): showing the first state on entering the
  lab, and the rule (shared with the Blighted Tunnel). Logs `[ExoLab729]`.
  """
  use BezgelorWorld.Script, map: [426]

  require Logger

  alias BezgelorWorld.Progress.PlayerCache
  alias BezgelorWorld.Script.Context
  alias BezgelorWorld.Scripts.PanelPuzzle

  @panels [18_662, 18_669, 18_670]
  @outer_control 18_677
  @inner_control 18_678
  @door 18_671
  @lab_zone 729
  @solved 1249
  @scientist 2
  @start [false, true, false]
  @dark [false, false, false]
  @open_ms 15_000

  @doc "The three panels, left to right."
  def panels, do: @panels

  @doc "What a Scientist sees before using a panel: only the middle one lit."
  def start, do: @start

  @doc "How long the door stays open (ms)."
  def open_ms, do: @open_ms

  @doc "The achievement the solved puzzle awards."
  def solved_achievement, do: @solved

  @doc "The lab's WorldZone."
  def lab_zone, do: @lab_zone

  @impl true
  def on_load(_ctx), do: {[], %{lit: %{}, opened: 0}}

  @impl true
  def on_enter_zone(%{path: @scientist, guid: guid} = player, @lab_zone, ctx) do
    s = Context.state(ctx)

    if Map.has_key?(s.lit, guid) or solved?(player),
      do: :ok,
      else: {PanelPuzzle.show(guid, @dark, @start), %{s | lit: Map.put(s.lit, guid, @start)}}
  end

  def on_enter_zone(_player, _zone, _ctx), do: :ok

  @impl true
  def on_activate(%{path: @scientist, guid: guid} = player, %{creature_id: cid}, _kind, ctx)
      when cid in @panels do
    s = Context.state(ctx)

    {shown_before, before} =
      case Map.fetch(s.lit, guid) do
        {:ok, lit} -> {lit, lit}
        :error -> {@dark, @start}
      end

    lit = PanelPuzzle.switch(before, Enum.find_index(@panels, &(&1 == cid)))
    shown = PanelPuzzle.show(guid, shown_before, lit)

    if PanelPuzzle.solved?(lit) do
      Logger.info("[ExoLab729] #{Map.get(player, :name)} solves the panels")
      {shown ++ [{:award, guid, @solved}], %{s | lit: Map.delete(s.lit, guid)}}
    else
      {shown, %{s | lit: Map.put(s.lit, guid, lit)}}
    end
  end

  def on_activate(player, %{creature_id: cid}, _kind, ctx)
      when cid in [@outer_control, @inner_control] do
    s = Context.state(ctx)
    opened = s.opened + 1

    Logger.info("[ExoLab729] #{Map.get(player, :name)} opens the Scientist door of Exo-Lab 729")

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

  defp solved?(%{character_id: id}) when is_integer(id),
    do: MapSet.member?(PlayerCache.get(id).achievements, @solved)

  defp solved?(_player), do: false
end
