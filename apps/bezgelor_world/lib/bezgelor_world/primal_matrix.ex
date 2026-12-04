defmodule BezgelorWorld.PrimalMatrix do
  @moduledoc """
  The Primal Matrix rules (pure): which allocations a player may add, what they cost, and what the
  matrix grants.

    * The nodes (PrimalMatrixNode) sit on a hex grid in axial coordinates (`positionX`, `positionY`,
      signed); each touches the six at (+1, 0), (-1, 0), (0, +1), (0, -1), (+1, -1), (-1, +1). The
      starter is the node whose `flags` has bit 0.
    * A node takes allocations when it is the starter or touches a node that has some (already, or
      added in the same request), up to its `maxAllocations`.
    * Each added allocation costs the node's essences, the character's own: Crimson, Cobalt, Viridian
      and Violet are its currencies (CurrencyType) 11, 12, 13 and 14.
    * A node gives its reward for the player's class (PrimalMatrixReward, four slots of type,
      objectId and value; PrimalMatrixRewardType 1 RewardProperty, 2 AbilityPoint, 3 AMPPoint,
      4 AbilityUnlock, 5 UnitProperty). Type 2 adds ability (tier) points, value x allocations
      (`ability_points/2`); type 4 is the ability whose SpellLevel row the node's allocations gate.
      Type 3 adds AMP points, value x allocations; their sum is what
      ServerPrimalMatrix carries; type 5 adds `value` x allocations to UnitProperty2 `objectId`
      (`properties/2`).
  """

  alias BezgelorData.Store

  @neighbours [{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, -1}, {-1, 1}]
  @essences [costRedEssence: 11, costBlueEssence: 12, costGreenEssence: 13, costPurpleEssence: 14]
  @reward_column %{
    1 => :primalMatrixRewardIdWarrior,
    2 => :primalMatrixRewardIdEngineer,
    3 => :primalMatrixRewardIdEsper,
    4 => :primalMatrixRewardIdMedic,
    5 => :primalMatrixRewardIdStalker,
    7 => :primalMatrixRewardIdSpellslinger
  }
  @ability_points 2
  @amp_points 3
  @unit_property 5

  @doc """
  Check `adds` (`[{node_id, added}]`) against a player's allocations `current` (`%{node_id => n}`):
  `{:ok, adds_map, costs}` (`costs` = `%{currency_id => amount}`), or `{:error, reason}`.
  """
  @spec validate(map(), [{non_neg_integer(), non_neg_integer()}]) :: {:ok, map(), map()} | {:error, atom()}
  def validate(current, adds) do
    adds = Enum.reduce(adds, %{}, fn {id, n}, acc -> Map.update(acc, id, n, &(&1 + n)) end)
    nodes = nodes()

    cond do
      adds == %{} -> {:error, :nothing}
      Enum.any?(adds, fn {id, n} -> n <= 0 or not Map.has_key?(nodes, id) end) -> {:error, :unknown_node}
      Enum.any?(adds, fn {id, n} -> Map.get(current, id, 0) + n > max(nodes[id].maxAllocations, 1) end) -> {:error, :full}
      not reachable?(nodes, current, Map.keys(adds)) -> {:error, :not_connected}
      true -> {:ok, adds, costs(nodes, adds)}
    end
  end

  # Every added node joins the matrix through the starter or a node that has allocations, taking
  # the added nodes in any order (each one accepted opens its neighbours).
  defp reachable?(nodes, current, added) do
    at = Map.new(nodes, fn {id, n} -> {position(n), id} end)
    taken = for {id, n} <- current, n > 0, into: MapSet.new(), do: id
    join(nodes, at, taken, added)
  end

  defp join(_nodes, _at, _taken, []), do: true

  defp join(nodes, at, taken, left) do
    case Enum.split_with(left, &(starter?(nodes[&1]) or touches?(nodes, at, &1, taken))) do
      {[], _rest} -> false
      {ok, rest} -> join(nodes, at, MapSet.union(taken, MapSet.new(ok)), rest)
    end
  end

  defp touches?(nodes, at, id, taken) do
    {x, y} = position(nodes[id])
    Enum.any?(@neighbours, fn {dx, dy} -> MapSet.member?(taken, Map.get(at, {x + dx, y + dy})) end)
  end

  defp starter?(node), do: Bitwise.band(node.flags || 0, 1) == 1

  defp costs(nodes, adds) do
    for {column, currency} <- @essences,
        amount = Enum.sum(for({id, n} <- adds, do: (Map.get(nodes[id], column) || 0) * n)),
        amount > 0,
        into: %{},
        do: {currency, amount}
  end

  @doc "The ability (tier) points a player of `class` gets from its allocations (type-2 rewards, value x allocations)."
  @spec ability_points(map(), integer() | nil) :: non_neg_integer()
  def ability_points(allocations, class) do
    allocations
    |> Enum.flat_map(fn {id, n} -> for {@ability_points, _object, value} <- rewards(id, class), do: value * n end)
    |> Enum.sum()
    |> trunc()
  end

  @doc "The AMP points a player of `class` gets from its allocations (type-3 rewards, value x allocations)."
  @spec amp_points(map(), integer() | nil) :: non_neg_integer()
  def amp_points(allocations, class) do
    allocations
    |> Enum.flat_map(fn {id, n} -> for {@amp_points, _object, value} <- rewards(id, class), do: value * n end)
    |> Enum.sum()
    |> trunc()
  end

  @doc "The unit properties a player of `class` gets from its allocations: `%{property_id => sum}` (type-5 rewards)."
  @spec properties(map(), integer() | nil) :: %{non_neg_integer() => float()}
  def properties(allocations, class) do
    for {id, n} <- allocations, {@unit_property, property, value} <- rewards(id, class), reduce: %{} do
      acc -> Map.update(acc, property, value * n, &(&1 + value * n))
    end
  end

  @doc "The rewards of node `id` for `class`: `[{type, object_id, value}]`, empty slots left out."
  @spec rewards(non_neg_integer(), integer() | nil) :: [{integer(), integer(), number()}]
  def rewards(id, class) do
    with {:ok, node} <- Store.get(:primal_matrix_nodes, id),
         column when column != nil <- Map.get(@reward_column, class),
         reward_id when is_integer(reward_id) and reward_id > 0 <- Map.get(node, column),
         {:ok, reward} <- Store.get(:primal_matrix_rewards, reward_id) do
      for k <- 0..3,
          type = Map.get(reward, :"primalMatrixRewardTypeEnum#{k}", 0),
          type > 0,
          do: {type, Map.get(reward, :"objectId#{k}", 0), Map.get(reward, :"value#{k}", 0)}
    else
      _ -> []
    end
  end

  defp nodes, do: Map.new(Store.list(:primal_matrix_nodes), &{&1.id, &1})

  defp position(node), do: {signed(node.positionX), signed(node.positionY)}

  defp signed(v) when is_integer(v) and v >= 0x8000_0000, do: v - 0x1_0000_0000
  defp signed(v) when is_integer(v), do: v
  defp signed(_), do: 0
end
