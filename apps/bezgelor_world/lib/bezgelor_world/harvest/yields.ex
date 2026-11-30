defmodule BezgelorWorld.Harvest.Yields do
  @moduledoc """
  What a harvest node gives (pure). No client table says what a node drops (the
  retail server's loot tables are lost), so the yields are **designed** from
  the client's supply satchel materials (TradeskillMaterial, by category and
  display order) and the node's TradeskillHarvestingInfo tier:

  | Tradeskill | Primary (always, 2-4) | Secondary (25%, 1) | Rare (5%, 1) |
  |---|---|---|---|
  | Mining (13) | the tier's ore chunk: Iron, Titanium, Platinum, Xenocite, Galactium | its crystal: Luminite, Zyphyrite, Hydrogem, Shadeslate, Novacite | its gem: Quartz, Sapphire, Diamond, Chrysalus, Starshard |
  | Relic Hunter (18) | the tier's Omni-Plasm: Standard to Kinetic | its Eldan part: Transformer to Acceleron | a reclaimed Eldan relic (tiers 2-5) |
  | Survivalist (15) | the tier's wood: Knotted Heartwood, Ironbark, Ancient, Augmented Hardwood, Primal Hardwood | - | - |
  | Farmer (20) | the plant of the node's name (Spirovine, Yellowbell, ...); an "Overgrown" node gives 3-6 | - | - |

  Item ids are the materials' `item2IdStatRevolution` (what the satchel
  holds). Nodes without a gathering tradeskill (quest objects to destroy, such
  as the Fallen Trees) give nothing. The ranges and chances are designed
  (`docs/design/designed-values.md`, Tradeskills).
  """

  alias BezgelorData.Tradeskills, as: Data

  @mining_id 13
  @survivalist_id 15
  @relic_id 18
  @farmer_id 20

  @primary {2, 4}
  @overgrown {3, 6}
  @secondary_chance 0.25
  @rare_chance 0.05

  # {primary, secondary, rare} by tier
  @mining %{
    1 => {81_821, 81_822, 81_823},
    2 => {81_830, 81_831, 81_832},
    3 => {81_839, 81_840, 81_841},
    4 => {81_848, 81_849, 81_850},
    5 => {81_857, 81_858, 81_859}
  }
  @relic %{
    1 => {14_781, 14_774, nil},
    2 => {14_782, 14_775, 14_987},
    3 => {14_783, 14_776, 14_992},
    4 => {14_784, 14_777, 14_997},
    5 => {16_565, 14_778, 15_002}
  }
  @survivalist %{1 => {14_700, nil, nil}, 2 => {14_701, nil, nil}, 3 => {14_702, nil, nil}, 4 => {14_703, nil, nil}, 5 => {14_704, nil, nil}}

  # TradeskillMaterialCategory "Herbs and Produce"
  @herbs_category 10

  @doc "The table of a node: `{primary, secondary, rare, primary_range}` or nil (gives nothing)."
  @spec table(map() | nil) :: {non_neg_integer(), non_neg_integer() | nil, non_neg_integer() | nil, {pos_integer(), pos_integer()}} | nil
  def table(%{tradeskill_id: @mining_id, tier: tier}), do: with_range(Map.get(@mining, tier), @primary)
  def table(%{tradeskill_id: @relic_id, tier: tier}), do: with_range(Map.get(@relic, tier), @primary)
  def table(%{tradeskill_id: @survivalist_id, tier: tier}), do: with_range(Map.get(@survivalist, tier), @primary)

  def table(%{tradeskill_id: @farmer_id, creature_id: creature_id}) do
    # The node is named after its herb, with a word more when it is overgrown
    # ("Overgrown Spirovine"), in any client language.
    name = creature_name(creature_id)

    case herb_item(name) do
      nil -> nil
      {item, ^name} -> {item, nil, nil, @primary}
      {item, _herb_name} -> {item, nil, nil, @overgrown}
    end
  end

  def table(_node), do: nil

  defp with_range(nil, _range), do: nil
  defp with_range({p, s, r}, range), do: {p, s, r, range}

  @doc """
  Roll a node's yield: `[%{kind: :item, item_id, count, quality, source: :harvest}]`.
  `rand` returns a float in [0, 1).
  """
  @spec roll(map() | nil, (-> float())) :: [map()]
  def roll(node, rand \\ &:rand.uniform/0) do
    case table(node) do
      nil ->
        []

      {primary, secondary, rare, {low, high}} ->
        [
          drop(primary, low + trunc(rand.() * (high - low + 1))),
          if(secondary && rand.() < @secondary_chance, do: drop(secondary, 1)),
          if(rare && rand.() < @rare_chance, do: drop(rare, 1))
        ]
        |> Enum.reject(&is_nil/1)
    end
  end

  defp drop(item_id, count) do
    quality =
      case BezgelorData.Store.get(:items, item_id) do
        {:ok, item} -> Map.get(item, :quality_id, 2)
        _ -> 2
      end

    %{kind: :item, item_id: item_id, count: count, quality: quality, source: :harvest}
  end

  defp creature_name(creature_id) do
    with {:ok, c} <- BezgelorData.Store.get(:tradeskill_creatures, creature_id),
         {:ok, name} <- BezgelorData.get_text(c.localizedTextIdName) do
      name |> String.replace(~r/\{p:[^}]*\}/, "") |> String.trim()
    else
      _ -> ""
    end
  end

  # The herb whose name is in the node's name (the longest, so a herb named
  # inside another herb's name is not taken for it): `{item_id, herb_name}`.
  defp herb_item(""), do: nil

  defp herb_item(name) do
    Data.materials_list()
    |> Enum.filter(&(&1.tradeskillMaterialCategoryId == @herbs_category))
    |> Enum.flat_map(fn m ->
      with {:ok, item} <- BezgelorData.get_item(m.item2IdStatRevolution),
           herb when is_binary(herb) and herb != "" <- item_name(item),
           true <- String.contains?(name, herb) do
        [{m.item2IdStatRevolution, herb}]
      else
        _ -> []
      end
    end)
    |> Enum.max_by(fn {_item, herb} -> String.length(herb) end, fn -> nil end)
  end

  defp item_name(item) do
    case BezgelorData.get_text(Map.get(item, :name_text_id, 0)) do
      {:ok, name} -> name |> String.replace(~r/\{p:[^}]*\}/, "") |> String.trim()
      _ -> ""
    end
  end
end
