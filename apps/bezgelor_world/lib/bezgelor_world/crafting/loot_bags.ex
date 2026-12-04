defmodule BezgelorWorld.Crafting.LootBags do
  @moduledoc """
  What a loot bag gives when it is opened. The client opens one with a right-click
  or the Salvage button (ClientItemUseLootBag); the server takes the bag and gives
  its contents. The loot bag item types are 449 (Loot Bag), 450 (Dye Loot Bag) and
  451 (Housing Decor Loot Chest). No client table holds what a bag contains, so
  every entry here is **designed** (`docs/design/designed-values.md`, "Loot bags").

  A loot bag never turns into crafting materials. One with no entry here is
  refused by `BezgelorWorld.Crafting.Salvage` and stays in the bags (`bag_type?/1`).

  Listed: Protostar's Revolutionary Rucksack 1-10 (80875-80884, required levels
  3, 5, 7, 10, 15, 20, 25, 30, 40, 50). Every new character gets the first one
  (CharacterCreation). Each holds the next rucksack and credits, 25 x the bag's
  required level squared copper (twenty kills of its level at the 1.25 x
  level^2 kill credits); the first also holds the two provisional mount
  licences (Velocirex 49854, Equivar 49979), as the 2016 notes say the
  rucksack gives provisional licences at level 3. Basis: the licences
  derived, everything else designed.

  Listed: the two Sacks of Service Tokens (84946 small, 84949 hefty; the
  tooltips say "a small quantity" and "a moderate quantity"). Each holds service
  tokens, the account currency (AccountCurrencyType 9, "Service Token"), on the
  account. The amounts are designed, the owner's call: 30 and 140, the small and
  moderate service-token bundles of the client's AccountItem table.
  """

  @bag_types [449, 450, 451]
  @rucksacks [80_875, 80_876, 80_877, 80_878, 80_879, 80_880, 80_881, 80_882, 80_883, 80_884]
  @licences [{49_854, 1}, {49_979, 1}]
  @credits_per_level_squared 25
  @service_token 9
  @token_sacks %{84_946 => 30, 84_949 => 140}

  @type contents :: %{
          items: [{non_neg_integer(), pos_integer()}],
          credits: non_neg_integer(),
          tokens: non_neg_integer()
        }

  @doc "Is this Item2Type a loot bag type (a bag, a dye bag or a decor chest)?"
  @spec bag_type?(integer() | nil) :: boolean()
  def bag_type?(type_id), do: type_id in @bag_types

  @doc "The account currency a token sack gives (AccountCurrencyType 9, Service Token)."
  @spec service_token() :: pos_integer()
  def service_token, do: @service_token

  @doc "The contents of a loot bag, or nil when it is not a designed bag."
  @spec contents(non_neg_integer()) :: contents() | nil
  def contents(item_id) do
    case {Enum.find_index(@rucksacks, &(&1 == item_id)), Map.get(@token_sacks, item_id)} do
      {nil, nil} ->
        nil

      {nil, tokens} ->
        %{items: [], credits: 0, tokens: tokens}

      {index, _} ->
        next = Enum.at(@rucksacks, index + 1)
        extra = if index == 0, do: @licences, else: []
        items = if(next, do: [{next, 1}], else: []) ++ extra

        %{
          items: items,
          credits: @credits_per_level_squared * required_level(item_id) ** 2,
          tokens: 0
        }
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
