defmodule BezgelorWorld.Harvest.Tools do
  @moduledoc """
  Gathering tools and their tiers. NexusForever has none. The client's data
  (reference):

    * The tools are items of Item2Types 201 (Mining: Laser Pickaxes), 272
      (Survivalist: Laser Chainsaws) and 273 (Relic Hunter: Relic Blasters),
      five of each from Novice to Expert (power levels 10, 20, 30, 40, 50) and
      one Harvesting Multi-Tool (538, power level 50) for all three. They go in
      the **Tool slot** (ItemSlot 7 WeaponTool, EquippedItem 6; the Character
      window's "Tool" slot).
    * Each tool carries a Prerequisite on the tradeskill tiers (type 19 rows
      with Equal comparisons and a chain over the tiers). Their meaning is not
      settled (they read as "tier not reached" rather than "tier reached"), so
      they are **not enforced** when equipping.
    * Each tool's **activate spell** is the gathering spell ("Novice's Laser
      Pickaxe - Harvesting - Mining - Tier 1"): a channel that damages the node
      each pulse, 15% a pulse for the Novice pickaxe against 25% for the Expert
      one (channel time 10 s against 6.5 s). Without a tool there is no
      gathering spell to cast.

  A tool is not needed to gather: any damage breaks a node
  (`BezgelorWorld.Zone.Harvest`), and the tool's gathering spell is one way of
  doing it.
  """

  alias BezgelorData.Store

  @tool_slot 6
  @multi_tool 538
  @types %{13 => 201, 15 => 272, 18 => 273}

  @doc "The EquippedItem slot of the tool (6)."
  def slot, do: @tool_slot

  @doc "Does a gathering tradeskill (Mining 13, Survivalist 15, Relic Hunter 18) have a tool of its own?"
  @spec needs_tool?(non_neg_integer() | nil) :: boolean()
  def needs_tool?(tradeskill_id), do: Map.has_key?(@types, tradeskill_id)

  @doc "Is this an Item2Type of a gathering tool?"
  @spec tool_type?(non_neg_integer()) :: boolean()
  def tool_type?(type_id), do: type_id in Map.values(@types) or type_id == @multi_tool

  @doc "The tier (1-5) of a tool item: its power level / 10 (0 for a test tool)."
  @spec tier(non_neg_integer()) :: 0..5
  def tier(item_id) do
    case Store.get(:items, item_id) do
      {:ok, %{power_level: pl}} when is_integer(pl) -> pl |> div(10) |> min(5)
      _ -> 0
    end
  end

  @doc "Does the tool item work for the tradeskill?"
  @spec matches?(non_neg_integer(), non_neg_integer()) :: boolean()
  def matches?(item_id, tradeskill_id) do
    case Store.get(:items, item_id) do
      {:ok, %{type_id: type}} -> type == @multi_tool or Map.get(@types, tradeskill_id) == type
      _ -> false
    end
  end

  @doc """
  The item id of the character's equipped tool, from its equipped items
  (`BezgelorDb.Schema.InventoryItem` rows or maps with `:slot, :item_id`).
  """
  @spec equipped_tool([map()]) :: non_neg_integer() | nil
  def equipped_tool(equipped), do: Enum.find_value(equipped, fn i -> if i.slot == @tool_slot, do: i.item_id end)
end
