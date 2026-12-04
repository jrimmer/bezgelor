defmodule BezgelorWorld.Scripts.ExoLab729Entrance do
  @moduledoc """
  The round door at the entrance of the Northern Wilds' Exo-Lab 729 ("Northern Wilds Eldan Door",
  Creature2 11276, "exo-lab 729 door - project 6650", a door: entity type 4 bound to the map prop
  300207). Nothing opened it, so the lab, its Scientist puzzle (`Scripts.ExoLab729Puzzle`), its
  datacube and its Eldan Information Construct could not be reached.

  It opens when a player who has achievement 3362 "Tower Control Panels" (the three consoles of
  the Ancient Tower scanned, `Scripts.AncientTowerConsoles`) comes within `open_range/0` of it, and
  shuts `open_ms/0` after the latest opening. The consoles' hints say why: each "is part of the
  locking mechanism of a portal system", "the portal it controls is not inside the tower" and "the
  cables outside the tower lead to the locked portal". The door has no activation spell and no
  prerequisite, and no quest names it.

  Designed (docs/design/designed-values.md, "Exo-Lab 729"): that the consoles are what unlocks this
  door is a reading of those texts (the video of the zone's Scientist missions does not show the
  door opening); the range and the time it stays open are our choices. The door is one unit for
  everyone: it opens for whoever is near it with a player who did the scans. Logs `[ExoLab729]`.
  """
  use BezgelorWorld.Script, creature: [11_276], range: 15.0

  require Logger

  alias BezgelorWorld.Progress.PlayerCache
  alias BezgelorWorld.Script.Context

  @key 3362
  @open_ms 40_000

  @doc "How close a player who did the scans comes to open the door (units)."
  def open_range, do: 15.0

  @doc "How long the door stays open after it opened (ms)."
  def open_ms, do: @open_ms

  @doc "The achievement that opens the door."
  def key_achievement, do: @key

  @impl true
  def on_load(_ctx), do: {[], %{opened: 0}}

  @impl true
  def on_enter_range(%{character_id: id} = player, ctx) when is_integer(id) do
    if MapSet.member?(PlayerCache.get(id).achievements, @key) do
      s = Context.state(ctx)
      opened = s.opened + 1
      Logger.info("[ExoLab729] #{player.name} opens the entrance of Exo-Lab 729")
      {[{:door, :self, :open}, {:timer, :close, @open_ms, opened}], %{s | opened: opened}}
    else
      :ok
    end
  end

  def on_enter_range(_player, _ctx), do: :ok

  @impl true
  def on_timer(:close, opened, ctx) do
    if Context.state(ctx).opened == opened, do: [{:door, :self, :close}], else: :ok
  end

  def on_timer(_name, _data, _ctx), do: :ok
end
