defmodule BezgelorWorld.Scripts.GrimveilCageDoors do
  @moduledoc """
  The two Cage Doors of the Moodie pen in Grimveil Enclave (Celestion, quest 6660 "Information
  Extraction", whose four tests are done on the Moodies inside the pen). Player reports: the gate to the
  cage pen does not open after accepting the quest.

  Each door is in the captured data as an object spawn of entity type 4 (Creature2 31974 "Cage
  Door", ActivePropIds 1337397 and 1337398, 17 m and 20 m from the objectives' marker
  WorldLocation2 23737), and its Creature2 row makes it a door a player opens: CreationTypeEnum 4
  (Door), activate spell 116 (a single Activate effect) within 3 m, with an activation prompt (text 283692). The
  zone loader skipped every door, so no unit stood in place of the client's own closed prop and
  there was nothing to open. `Zone.Creatures` now spawns these doors shut (`@scripted_doors`) and
  this script opens a door when its own activation succeeds (`{:door, :self, :open}`, StandState
  State1, as NexusForever's `DoorEntity`).

  Designed (docs/design/designed-values.md, "Grimveil cage doors"): how long a door stays open is
  our choice (`open_ms/0`, 10 minutes, renewed by every use, as the Camp Icefury fence door), then it
  shuts; it opens again from either side the same way. Logs `[CageDoor]`.
  """
  use BezgelorWorld.Script, creature: [31_974]

  require Logger

  alias BezgelorWorld.Script.Context

  @open_ms 600_000

  @doc "How long a cage door stays open after it is used (ms)."
  def open_ms, do: @open_ms

  @impl true
  def on_load(_ctx), do: {[], %{uses: 0}}

  @impl true
  def on_activate(player, _unit, :activate, ctx) do
    s = Context.state(ctx)
    uses = s.uses + 1

    Logger.info("[CageDoor] #{Map.get(player, :name)} opens a Grimveil cage door (use #{uses})")

    {[{:door, :self, :open}, {:timer, :close, @open_ms, uses}], %{s | uses: uses}}
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  # Only the latest use closes the door: an earlier timer finds a newer use and does nothing.
  @impl true
  def on_timer(:close, uses, ctx) do
    if Context.state(ctx).uses == uses, do: [{:door, :self, :close}], else: :ok
  end

  def on_timer(_name, _data, _ctx), do: :ok
end
