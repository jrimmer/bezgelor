defmodule BezgelorWorld.Crafting.LootBags do
  @moduledoc """
  What a loot bag (Item2Type 449) gives when it is opened. The client opens one
  with a right-click or the Salvage button (ClientItemUseLootBag); the server
  takes the bag and gives its contents. No client table holds the contents, so
  every entry here is **designed** (`docs/design/designed-values.md`, "Loot
  bags"); a bag that is not listed keeps the ordinary salvage of
  `BezgelorWorld.Crafting.Salvage`.

  Listed: Protostar's Revolutionary Rucksack 1-10 (80875-80884, required levels
  3, 5, 7, 10, 15, 20, 25, 30, 40, 50). Every new character gets the first one
  (CharacterCreation). Each holds the next rucksack and credits, 25 x the bag's
  required level squared copper (twenty kills of its level at the 1.25 x
  level^2 kill credits); the first also holds the two provisional mount
  licences (Velocirex 49854, Equivar 49979), as the 2016 notes say the
  rucksack gives provisional licences at level 3. Basis: the licences
  derived, everything else designed.
  """

  @rucksacks [80_875, 80_876, 80_877, 80_878, 80_879, 80_880, 80_881, 80_882, 80_883, 80_884]
  @licences [{49_854, 1}, {49_979, 1}]
  @credits_per_level_squared 25

  @type contents :: %{items: [{non_neg_integer(), pos_integer()}], credits: non_neg_integer()}

  @doc "The contents of a loot bag, or nil when it is not a designed bag."
  @spec contents(non_neg_integer()) :: contents() | nil
  def contents(item_id) do
    case Enum.find_index(@rucksacks, &(&1 == item_id)) do
      nil ->
        nil

      index ->
        next = Enum.at(@rucksacks, index + 1)
        extra = if index == 0, do: @licences, else: []
        items = if(next, do: [{next, 1}], else: []) ++ extra
        %{items: items, credits: @credits_per_level_squared * required_level(item_id) ** 2}
    end
  end

  @doc "The level a character needs to open the bag (Item2 requiredLevel; 0 when none)."
  @spec required_level(non_neg_integer()) :: non_neg_integer()
  def required_level(item_id) do
    case BezgelorData.Store.get(:items, item_id) do
      {:ok, %{required_level: level}} when is_integer(level) -> level
      _ -> 0
    end
  end
end
