defmodule BezgelorWorld.RapidTransport do
  @moduledoc """
  The price of a Rapid Transport to a TaxiNode, in copper, as the client works it out for the
  taxi map's `monCostRapidTransport` (WildStar64.exe 0x1404af1e0, called by 0x1404adc50 from the
  map's destination list 0x140706140):

    * base = the node's `contentTier` x GameFormula 1310 `datafloat0` x GameFormula 952
      `datafloat0` (tier 1: 40 x 132.75 = 5,310);
    * to a node in the player's world: base + the distance (metres) from the player to the
      node's WorldLocation2;
    * to another world: base + `contentTier` x GameFormula 1310 `datafloat01` (2,500 a tier);
    * truncated to whole copper.

  The client shows another price, in another currency, when the player holds a certain spell
  state (0x1404af440); that case is not modelled here, the Rapid Transport spell's cooldown keeps
  the player from travelling then anyway.
  """

  alias BezgelorData.Store

  @formula_rates 1310
  @formula_scale 952

  @doc "The fare to TaxiNode `node_id` from `position` in world `world_id`, or `:error`."
  @spec price(non_neg_integer(), non_neg_integer() | nil, {number(), number(), number()}) ::
          {:ok, non_neg_integer()} | :error
  def price(node_id, world_id, {x, y, z}) do
    with {:ok, node} <- Store.get_taxi_node(node_id),
         {:ok, location} <- Store.get_world_location(node.worldLocation2Id),
         {:ok, rates} <- Store.get_game_formula(@formula_rates),
         {:ok, scale} <- Store.get_game_formula(@formula_scale) do
      tier = Map.get(node, :contentTier, 0) || 0
      base = tier * rates.datafloat0 * scale.datafloat0

      fare =
        if location.worldId == world_id do
          dx = x - location.position0
          dy = y - location.position1
          dz = z - location.position2
          base + :math.sqrt(dx * dx + dy * dy + dz * dz)
        else
          base + tier * rates.datafloat01
        end

      {:ok, trunc(fare)}
    else
      _ -> :error
    end
  end
end
