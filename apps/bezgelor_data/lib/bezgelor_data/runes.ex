defmodule BezgelorData.Runes do
  @moduledoc """
  Runes and rune slots (pure, from the client's tables).

  **Elements.** The client's rune slot types are the crafting groups' numbers:
  Air 1, Water 2, Earth 3, Fire 4, Logic 5, Life 6, Fusion 7 (3 bits in an
  item's RandomGlyphData; `Item.CodeEnumRuneType` and the network `RuneType`
  number them 7 to 13, the same order). A rune item's element is its Item2Type
  (reference): "Fire Rune - Basic" (352-358) and "- Set" (419-425) are single
  elements, "Steam Rune" and the other fifteen combinations (404-418, 426-441)
  fit either of their two elements, and a "Fusion Rune" fits any slot.

  **Slots.** `ItemQuality` gives each quality `defaultRunes` and `maxRunes`
  (Good 1 and 2 up to Artifact 5 and 6; reference); a few dozen dungeon items
  carry fixed sockets (Item2.itemRuneInstanceId -> ItemRuneInstance, e.g.
  Life, Logic, Fusion); a slot the maker adds can be any element. Which
  elements a drop's own default slots have is not in a table (the
  ItemRuneSlotRandomization table is empty in this client): they are drawn at
  random, deterministically from the item's id, once (designed).
  """

  alias BezgelorData.Store

  @air 1
  @water 2
  @earth 3
  @fire 4
  @logic 5
  @life 6
  @fusion 7

  @rune_family 33
  @gear_families [1, 2, 26]
  @min_quality 3
  @max_slots 8

  # Item2Type -> the elements a rune of that type fits. Single elements, in the
  # order fire, water, earth, air, life, logic, fusion: 352-358 ("- Basic") and
  # 419-425 ("- Set"). Combinations, in the order below: 404-418 and 426-441
  # (432 is not a rune type).
  @single_order [@fire, @water, @earth, @air, @life, @logic, @fusion]
  @combo_order [
    [@fire, @water],
    [@fire, @earth],
    [@fire, @air],
    [@fire, @life],
    [@fire, @logic],
    [@water, @earth],
    [@water, @air],
    [@water, @life],
    [@water, @logic],
    [@earth, @air],
    [@earth, @life],
    [@earth, @logic],
    [@air, @life],
    [@air, @logic],
    [@life, @logic]
  ]
  @type_elements Map.new(
                   Enum.zip(352..358, @single_order) ++
                     Enum.zip(419..425, @single_order) ++
                     Enum.zip(404..418, @combo_order) ++
                     Enum.zip(Enum.to_list(426..431) ++ Enum.to_list(433..441), @combo_order),
                   fn
                     {type, [_, _] = pair} -> {type, pair}
                     {type, 7} -> {type, Enum.to_list(1..7)}
                     {type, element} -> {type, [element]}
                   end
                 )

  @doc "Element numbers: `%{air: 1, ..., fusion: 7}`."
  def elements, do: %{air: @air, water: @water, earth: @earth, fire: @fire, logic: @logic, life: @life, fusion: @fusion}

  @doc "The most rune slots the message carries."
  def max_slots, do: @max_slots

  @doc "The element name of a slot type (for logs and the portal)."
  def element_name(type), do: Enum.at(~w(none air water earth fire logic life fusion), type, "?")

  # -- runes ------------------------------------------------------------------------------

  @doc """
  The elements a rune item fits, or nil when the item is not a rune: a single
  element, two for a combination rune, every element for a Fusion rune.
  """
  @spec rune_elements(non_neg_integer()) :: [1..7] | nil
  def rune_elements(item_id) do
    case Store.get(:items, item_id) do
      {:ok, %{family_id: @rune_family, type_id: type}} -> Map.get(@type_elements, type)
      _ -> nil
    end
  end

  @doc "Does a rune fit a slot of `slot_type`? A Fusion slot takes any rune, any slot takes a Fusion rune."
  @spec fits?([1..7], 1..7) :: boolean()
  def fits?(_rune_elements, @fusion), do: true
  def fits?(rune_elements, slot_type), do: @fusion in rune_elements or slot_type in rune_elements

  # -- items ------------------------------------------------------------------------------

  @doc "The fixed sockets of an item (slot types 1-7) from its ItemRuneInstance, or nil."
  @spec fixed_sockets(non_neg_integer()) :: [1..7] | nil
  def fixed_sockets(item_id) do
    with {:ok, %{itemRuneInstanceId: id}} <- Store.get(:item_rune_links, item_id),
         {:ok, instance} <- Store.get(:item_rune_instances, id),
         true <- instance.definedSocketCount > 0 do
      for i <- 0..(instance.definedSocketCount - 1), type = Map.get(instance, :"definedSocketType0#{i}", 0), type >= 7, do: type - 6
    else
      _ -> nil
    end
  end

  @doc "Can the item carry rune slots of its own (equippable armour and weapons of good quality or better)?"
  @spec gear?(map()) :: boolean()
  def gear?(%{family_id: family, quality_id: quality, type_id: type}) when family in @gear_families and quality >= @min_quality do
    with {:ok, %{itemSlotId: slot}} <- Store.get(:item_types, type),
         {:ok, %{equippedSlotFlags: flags}} <- Store.get(:item_slots, slot) do
      flags != 0
    else
      _ -> false
    end
  end

  def gear?(_), do: false

  @doc """
  The most rune slots an item can have: its quality's `maxRunes` (never fewer
  than its fixed sockets); 0 for an item that cannot carry runes.
  """
  @spec max_for(map()) :: non_neg_integer()
  def max_for(%{id: id} = item) do
    fixed = fixed_sockets(id) || []

    if fixed != [] or gear?(item) do
      quality = Map.get(Store.get(:item_qualities, item.quality_id) |> ok_or(%{}), :maxRunes, 0)
      min(max(quality, length(fixed)), @max_slots)
    else
      0
    end
  end

  @doc """
  The slot types a fresh item has: its fixed sockets, or its quality's
  `defaultRunes` slots of random elements (never Fusion), drawn from `seed`
  (the item's database id, so the same item always has the same slots).
  """
  @spec default_slots(map(), integer()) :: [1..7]
  def default_slots(%{id: id} = item, seed) do
    case fixed_sockets(id) do
      [_ | _] = fixed ->
        fixed

      _ ->
        if gear?(item) do
          count = Map.get(Store.get(:item_qualities, item.quality_id) |> ok_or(%{}), :defaultRunes, 0)
          s = :rand.seed_s(:exsss, {seed, id, 17})
          {types, _} = Enum.map_reduce(List.duplicate(nil, count), s, fn _, s -> {t, s} = :rand.uniform_s(6, s); {t, s} end)
          types
        else
          []
        end
    end
  end

  defp ok_or({:ok, v}, _), do: v
  defp ok_or(_, default), do: default
end
