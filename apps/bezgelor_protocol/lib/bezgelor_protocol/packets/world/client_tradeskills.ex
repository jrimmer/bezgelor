defmodule BezgelorProtocol.Packets.World.ClientTradeskills do
  @moduledoc """
  Readers for the client's tradeskill, crafting and supply satchel messages,
  from the client's own pack functions (`docs/community/protocol/families/tradeskills.md`,
  `families/items.md`; the Lua calls that send them are described in
  `docs/research/2026-10-11-crafting.md`).

  | Opcode | Message | Fields |
  |---|---|---|
  | 0x012A | ClientItemMoveToSupplySatchel | item guid u64, amount u32 |
  | 0x015E | ClientItemUseLootBag | location 9, bag index u32, item guid u64 (the Salvage button, a loot bag's right-click) |
  | 0x0184 | ClientItemMoveFromSupplySatchel | material 14, amount u32, location 9, bag index u32 |
  | 0x084A | ClientCraftingAdditive | station unit u32, additive item 18, catalyst item 18 |
  | 0x084D | ClientCraftingAbandon | (empty) |
  | 0x084E | ClientTradeskillPickTalent | tradeskill u32, tier u32, bonus u32 |
  | 0x084F | ClientCraftingComplexCraft | spellcast u32, station unit u32, schematic u32, temp u64, power core item 18, AP/SP split delta u32, count 3, count x u32 charge counts |
  | 0x0850 | ClientCraftingSimpleCraft | spellcast u32, station unit u32, schematic u32 |
  | 0x0851 | ClientCraftingCraftItem | spellcast u32, station unit u32, schematic u32, count u32, catalyst item 18 |
  | 0x0852 | ClientCraftingCraftItemAutoCraft | spellcast u32, station unit u32, schematic u32, count u32 |
  | 0x0857 | ClientTradeskillLearn | tradeskill to learn u32, tradeskill to drop u32 |
  | 0x0859 | ClientCraftingRuneSlotAdd | item guid u64, not-fusion 1, rune type 5 |
  | 0x085A | ClientCraftingRuneSlotClear | item guid u64, slot index u32, recover rune 1, use group currency 1 |
  | 0x085B | ClientCraftingRuneInstall | item guid u64, count u32, count x rune item u32 (0 = leave the slot) |
  | 0x085C | ClientCraftingRuneSlotReroll | item guid u64, slot index u32, rune type 5 |
  | 0x0858 | ClientTradeskillResetTalents | tradeskill u32 |

  `read(opcode, payload)` returns `{:ok, map}` or `{:error, reason}`.
  """

  alias BezgelorProtocol.PacketReader
  alias BezgelorProtocol.Packets.World.ClientItemMove

  @spec read(atom(), binary()) :: {:ok, map()} | {:error, term()}
  def read(opcode, payload), do: do_read(opcode, PacketReader.new(payload))

  defp do_read(:client_item_move_to_supply_satchel, r) do
    with {:ok, guid, r} <- PacketReader.read_bits(r, 64),
         {:ok, amount, _} <- PacketReader.read_bits(r, 32),
         do: {:ok, %{item_guid: guid, amount: amount}}
  end

  defp do_read(:client_item_use_loot_bag, r) do
    with {:ok, %{location: location, bag_index: index}, r} <- ClientItemMove.read_location(r),
         {:ok, guid, _} <- PacketReader.read_bits(r, 64),
         do: {:ok, %{location: location, bag_index: index, item_guid: guid}}
  end

  defp do_read(:client_item_move_from_supply_satchel, r) do
    with {:ok, material_id, r} <- PacketReader.read_bits(r, 14),
         {:ok, amount, r} <- PacketReader.read_bits(r, 32),
         {:ok, location, r} <- PacketReader.read_bits(r, 9),
         {:ok, bag_index, _} <- PacketReader.read_bits(r, 32),
         do: {:ok, %{material_id: material_id, amount: amount, location: location, bag_index: bag_index}}
  end

  defp do_read(:client_crafting_additive, r) do
    with {:ok, station, r} <- PacketReader.read_bits(r, 32),
         {:ok, additive, r} <- PacketReader.read_bits(r, 18),
         {:ok, catalyst, _} <- PacketReader.read_bits(r, 18),
         do: {:ok, %{station_unit_id: station, additive_item_id: additive, catalyst_item_id: catalyst}}
  end

  defp do_read(:client_crafting_abandon, _r), do: {:ok, %{}}

  defp do_read(:client_tradeskill_pick_talent, r) do
    with {:ok, [tradeskill, tier, bonus], _} <- uints(r, 3),
         do: {:ok, %{tradeskill_id: tradeskill, tier: tier, bonus_id: bonus}}
  end

  defp do_read(:client_crafting_complex_craft, r) do
    with {:ok, base, r} <- simple(r),
         {:ok, temp, r} <- PacketReader.read_bits(r, 64),
         {:ok, power_core, r} <- PacketReader.read_bits(r, 18),
         {:ok, split, r} <- PacketReader.read_bits(r, 32),
         {:ok, count, r} <- PacketReader.read_bits(r, 3),
         {:ok, charges, _} <- uints(r, count) do
      {:ok, Map.merge(base, %{temp: temp, power_core_item_id: power_core, ap_sp_split_delta: split, charge_counts: charges})}
    end
  end

  defp do_read(:client_crafting_simple_craft, r) do
    with {:ok, base, _} <- simple(r), do: {:ok, base}
  end

  defp do_read(:client_crafting_craft_item, r) do
    with {:ok, base, r} <- simple(r),
         {:ok, count, r} <- PacketReader.read_bits(r, 32),
         {:ok, catalyst, _} <- PacketReader.read_bits(r, 18),
         do: {:ok, Map.merge(base, %{count: count, catalyst_item_id: catalyst})}
  end

  defp do_read(:client_crafting_craft_item_auto_craft, r) do
    with {:ok, base, r} <- simple(r),
         {:ok, count, _} <- PacketReader.read_bits(r, 32),
         do: {:ok, Map.put(base, :count, count)}
  end

  defp do_read(:client_tradeskill_learn, r) do
    with {:ok, [learn, drop], _} <- uints(r, 2), do: {:ok, %{learn: learn, drop: drop}}
  end

  defp do_read(:client_tradeskill_reset_talents, r) do
    with {:ok, [tradeskill], _} <- uints(r, 1), do: {:ok, %{tradeskill_id: tradeskill}}
  end

  defp do_read(:client_crafting_rune_slot_add, r) do
    with {:ok, guid, r} <- PacketReader.read_bits(r, 64),
         {:ok, chosen, r} <- PacketReader.read_bits(r, 1),
         {:ok, type, _} <- PacketReader.read_bits(r, 5),
         do: {:ok, %{item_guid: guid, not_fusion: chosen == 1, rune_type: type}}
  end

  defp do_read(:client_crafting_rune_slot_clear, r) do
    with {:ok, guid, r} <- PacketReader.read_bits(r, 64),
         {:ok, slot, r} <- PacketReader.read_bits(r, 32),
         {:ok, recover, r} <- PacketReader.read_bits(r, 1),
         {:ok, group, _} <- PacketReader.read_bits(r, 1),
         do: {:ok, %{item_guid: guid, slot_index: slot, recover: recover == 1, use_group_currency: group == 1}}
  end

  defp do_read(:client_crafting_rune_install, r) do
    with {:ok, guid, r} <- PacketReader.read_bits(r, 64),
         {:ok, count, r} <- PacketReader.read_bits(r, 32),
         true <- count <= 16 or {:error, :too_many_runes},
         {:ok, runes, _} <- uints(r, count),
         do: {:ok, %{item_guid: guid, rune_item_ids: runes}}
  end

  defp do_read(:client_crafting_rune_slot_reroll, r) do
    with {:ok, guid, r} <- PacketReader.read_bits(r, 64),
         {:ok, slot, r} <- PacketReader.read_bits(r, 32),
         {:ok, type, _} <- PacketReader.read_bits(r, 5),
         do: {:ok, %{item_guid: guid, slot_index: slot, rune_type: type}}
  end

  defp do_read(opcode, _r), do: {:error, {:unknown_opcode, opcode}}

  defp simple(r) do
    with {:ok, [spellcast, station, schematic], r} <- uints(r, 3),
         do: {:ok, %{spellcast_id: spellcast, station_unit_id: station, schematic_id: schematic}, r}
  end

  defp uints(r, n), do: uints(r, n, [])
  defp uints(r, 0, acc), do: {:ok, Enum.reverse(acc), r}

  defp uints(r, n, acc) do
    with {:ok, v, r} <- PacketReader.read_bits(r, 32), do: uints(r, n - 1, [v | acc])
  end
end
