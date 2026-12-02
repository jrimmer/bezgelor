defmodule BezgelorWorld.Scripts.CampIcefuryBarrier do
  @moduledoc """
  The fence of Camp Icefury (Northern Wilds, quest 3963 "More Important Than Revenge"):
  the Barrier Control Panel (Creature2 12653, activate spell 1817, "Deactivating Fence") opens
  the Icefury Fence Door (Creature2 16799), the invisible door unit that closes the gap in the
  camp's perimeter in front of the Dominion ships. Production reports 22, 36, 58, 59, 145, 308
  (bez-ujtb): the panel "does nothing" and an invisible barrier still blocks the way.

  Both units are in the captured data (the door is an object spawn of entity type 4 at
  4488.4, -701.5, -5188.6, 6.4 m from the panel at 4488.8, -701.0, -5182.2), so the panel's cast
  succeeded and the door stayed shut: nothing joined them. A door is a unit whose StandState
  is State0 (closed) or State1 (open), as in NexusForever's `DoorEntity`; the zone sends the
  state with `ServerEntityStandState` (`{:door, who, :open | :close}`).

  Designed (docs/design/designed-values.md, "Camp Icefury fence"): that the panel opens this
  door is read from the unit names and the quest text ("disable the barrier around those
  ships"); how long it stays open is our choice (`open_ms/0`, 10 minutes, renewed by every
  use of the panel). Logs `[Barrier]`.
  """
  use BezgelorWorld.Script, map: [426]

  require Logger

  alias BezgelorWorld.Script.Context

  @panel 12_653
  @door 16_799
  @open_ms 600_000

  @doc "How long the fence door stays open after the panel is used (ms)."
  def open_ms, do: @open_ms

  @impl true
  def on_load(_ctx), do: {[], %{uses: 0}}

  @impl true
  def on_activate(player, %{creature_id: @panel}, _kind, ctx) do
    s = Context.state(ctx)
    uses = s.uses + 1

    Logger.info("[Barrier] #{Map.get(player, :name)} opens the Camp Icefury fence door (use #{uses})")

    {[{:door, {:creature_id, @door}, :open}, {:timer, :close, @open_ms, uses}], %{s | uses: uses}}
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok

  # Only the latest use closes the door: an earlier timer finds a newer use and does nothing.
  @impl true
  def on_timer(:close, uses, ctx) do
    if Context.state(ctx).uses == uses,
      do: [{:door, {:creature_id, @door}, :close}],
      else: :ok
  end

  def on_timer(_name, _data, _ctx), do: :ok
end
