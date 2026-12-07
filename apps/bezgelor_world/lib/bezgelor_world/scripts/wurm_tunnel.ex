defmodule BezgelorWorld.Scripts.WurmTunnel do
  @moduledoc """
  The mining micro-instances: now and then a mined node leaves a Wurm Tunnel (Creature2 35379,
  "Mining Discovery"); activating it (spell 39229) takes the player into the zone's
  MiningMicro<Zone> world (World type 10, `mining-micro-instances.json`), whose Escape Rope
  (Creature2 67438, InstancePortal 154, an exit) brings it back out.

  The zone is the root WorldZone under the node (Whitevale 137, Celestion 248, Galeras 29: the
  three mines with a known arrival). Designed: the chance of a tunnel per mined node
  (`chance/0`, 2 %) and how long it stays (`stay_ms/0`, 2 minutes). Logs `[WurmTunnel]`.
  """
  use BezgelorWorld.Script, map: [22, 51]

  require Logger

  alias BezgelorData.{Store, ZoneMap}
  alias BezgelorWorld.Zone.Creatures

  @tunnel 35_379
  @mining 13
  @chance 0.02
  @stay_ms 120_000
  @mines %{137 => 3164, 248 => 3159, 29 => 3162}

  def chance, do: @chance
  def stay_ms, do: @stay_ms

  @doc "The MiningMicro world of the zone at a position, or nil."
  @spec mine(non_neg_integer(), {number(), number(), number()}) :: non_neg_integer() | nil
  def mine(world_id, position) do
    case ZoneMap.zone_at(world_id, position) do
      {:ok, zone} -> zone |> root() |> then(&@mines[&1])
      _ -> nil
    end
  end

  defp root(zone, depth \\ 0) do
    case Store.get(:zones, zone) do
      {:ok, %{parent_zone_id: p}} when is_integer(p) and p > 0 and depth < 16 -> root(p, depth + 1)
      _ -> zone
    end
  end

  @doc "A mining node was gathered (`Zone.Harvest`): maybe a Wurm Tunnel where it stood."
  @spec mined(map(), map(), map() | nil) :: map()
  def mined(state, %{position: {x, y, z} = pos}, %{tradeskill_id: @mining}) do
    with true <- :rand.uniform() < @chance,
         world when is_integer(world) <- mine(state.zone_id, pos),
         {{:ok, guid}, zc} <-
           Creatures.spawn_dynamic(state.zone_creatures, %{creature_id: @tunnel, position: [x, y, z], field_unit: :wurm_tunnel}) do
      Logger.info("[WurmTunnel] tunnel #{guid} to world #{world} at #{inspect(pos)}", zone_id: state.zone_id)
      Process.send_after(self(), {:despawn_field_unit, guid}, @stay_ms)
      %{state | zone_creatures: zc}
    else
      _ -> state
    end
  end

  def mined(state, _node, _info), do: state

  @impl true
  def on_activate(player, %{creature_id: @tunnel, position: pos} = unit, _kind, ctx) do
    case mine(ctx.z.zone_id, pos) do
      nil ->
        :ok

      world ->
        Logger.info("[WurmTunnel] #{Map.get(player, :name)} goes down to world #{world}")
        [{:despawn, unit.guid}, {:teleport, player.guid, %{world_id: world, position: :entrance, instance: %{}}}]
    end
  end

  def on_activate(_player, _unit, _kind, _ctx), do: :ok
end
