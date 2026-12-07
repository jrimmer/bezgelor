defmodule BezgelorProtocol.Packets.World.ServerPlayerCreate do
  @moduledoc """
  Server packet with full player data sent after world entry.

  This is the main packet containing all player state:
  - Inventory items
  - Money (16 currency types)
  - XP and rest bonus
  - Faction data
  - Pets, costumes, dyes
  - Tradeskill materials
  - Character entitlements

  ## Wire Format (from NexusForever)

  ```
  inventory_count     : uint32
  inventory[]         : InventoryItem (complex)
  money[16]           : uint64[16] - currencies
  xp                  : uint32
  rest_bonus_xp       : uint32
  item_proficiencies  : 32 bits
  elder_points        : uint32
  daily_elder_points  : uint32
  spec_index          : 3 bits
  bonus_power         : uint16
  unknown_a0          : uint32
  faction_data        : Faction struct
  pets_count          : uint32
  pets[]              : Pet struct
  input_key_set       : uint32
  bind_point_id       : uint16 - BindPoint.tbl id (0 = none): the client keeps it as the
                        player's bind point (WildStar64 0x1403b5f80 stores struct +0xd4 in
                        the field GameLib.HasBindPoint() tests)
  active_costume_idx  : int32 (signed)
  unknown_c4          : uint32
  unknown_c8          : uint32
  unlocked_amps_count : 6 bits - the AMPs (EldanAugmentation) unlocked by item, the list
  unlocked_amps[]     : uint16   that AMP edits and prerequisite 231 check (the same
                        list ServerUnlockedAmps sends, which is how they reach it here)
  tradeskill_mats[512]: uint16[512]
  gear_score          : float32
  is_pvp_server       : bool
  matching_flags      : uint32
  entitlements_count  : uint32
  entitlements[]      : CharacterEntitlement struct
  ```
  """

  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.NetworkItem

  defstruct xp: 0,
            rest_bonus_xp: 0,
            item_proficiencies: 0,
            elder_points: 0,
            daily_elder_points: 0,
            spec_index: 0,
            bonus_power: 0,
            faction_id: 166,
            active_costume_index: -1,
            input_key_set: 0,
            gear_score: 0.0,
            is_pvp_server: false,
            matching_flags: 0,
            inventory: [],
            money: %{},
            # [{Faction2 id, reputation amount}] (NexusForever ReputationManager)
            reputations: [],
            # BindPoint.tbl id the character is bound to (0 = none)
            bind_point_id: 0,
            # [{Entitlement id, count}] (NexusForever CharacterEntitlementManager)
            entitlements: [],
            # Supply satchel: the count of each TradeskillMaterial id (index), up to 512
            # (NexusForever SupplySatchelManager.BuildNetworkPacket; BezgelorWorld.SupplySatchel)
            tradeskill_materials: []

  @type t :: %__MODULE__{
          xp: non_neg_integer(),
          rest_bonus_xp: non_neg_integer(),
          item_proficiencies: non_neg_integer(),
          elder_points: non_neg_integer(),
          daily_elder_points: non_neg_integer(),
          spec_index: non_neg_integer(),
          bonus_power: non_neg_integer(),
          faction_id: non_neg_integer(),
          active_costume_index: integer(),
          input_key_set: non_neg_integer(),
          gear_score: float(),
          is_pvp_server: boolean(),
          matching_flags: non_neg_integer(),
          inventory: [map()],
          money: %{pos_integer() => non_neg_integer()},
          reputations: [{non_neg_integer(), number()}],
          bind_point_id: non_neg_integer(),
          entitlements: [{non_neg_integer(), non_neg_integer()}]
        }

  @impl true
  def opcode, do: :server_player_create

  @impl true
  @spec write(t(), PacketWriter.t()) :: {:ok, PacketWriter.t()}
  def write(%__MODULE__{} = packet, writer) do
    writer =
      writer
      # Inventory count and items
      |> PacketWriter.write_uint32(length(packet.inventory))
      |> write_inventory_items(packet.inventory)
      # Money[16]: amount of CurrencyType id i+1 at index i
      |> write_money(packet.money)
      # XP
      |> PacketWriter.write_bits(packet.xp, 32)
      # Rest bonus XP
      |> PacketWriter.write_bits(packet.rest_bonus_xp, 32)
      # Item proficiencies
      |> PacketWriter.write_bits(packet.item_proficiencies, 32)
      # Elder points
      |> PacketWriter.write_bits(packet.elder_points, 32)
      # Daily elder points
      |> PacketWriter.write_bits(packet.daily_elder_points, 32)
      # Spec index (3 bits)
      |> PacketWriter.write_bits(packet.spec_index, 3)
      # Bonus power (uint16)
      |> PacketWriter.write_bits(packet.bonus_power, 16)
      # Unknown A0
      |> PacketWriter.write_bits(0, 32)
      # Faction data: faction_id (14 bits), reputation count (uint16) and
      # [Faction2 id 14 bits, amount float32] per faction
      |> PacketWriter.write_bits(packet.faction_id, 14)
      |> PacketWriter.write_bits(length(packet.reputations), 16)
      |> write_reputations(packet.reputations)
      # Pets count
      |> PacketWriter.write_bits(0, 32)
      # Input key set
      |> PacketWriter.write_bits(packet.input_key_set, 32)
      # Bind point id (uint16): what GameLib.HasBindPoint() tests
      |> PacketWriter.write_bits(packet.bind_point_id, 16)
      # Active costume index (int32 - signed, -1 = none)
      |> write_signed_int32(packet.active_costume_index)
      # Unknown C4
      |> PacketWriter.write_bits(0, 32)
      # Unknown C8
      |> PacketWriter.write_bits(0, 32)
      # Unlocked AMPs count (6 bits): none here, ServerUnlockedAmps sends them
      |> PacketWriter.write_bits(0, 6)
      # Tradeskill materials[512] - all zeros
      |> write_tradeskill_materials(packet.tradeskill_materials)
      # Gear score (float)
      |> PacketWriter.write_float32_bits(packet.gear_score)
      # Is PvP server (bool)
      |> PacketWriter.write_bits(if(packet.is_pvp_server, do: 1, else: 0), 1)
      # Matching eligibility flags
      |> PacketWriter.write_bits(packet.matching_flags, 32)
      # Character entitlements: count, then [Entitlement 14 bits, Count 32 bits]
      |> PacketWriter.write_bits(length(packet.entitlements), 32)
      |> write_entitlements(packet.entitlements)
      |> PacketWriter.flush_bits()

    {:ok, writer}
  end

  defp write_entitlements(writer, entitlements) do
    Enum.reduce(entitlements, writer, fn {id, count}, w ->
      w
      |> PacketWriter.write_bits(id, 14)
      |> PacketWriter.write_bits(count, 32)
    end)
  end

  defp write_reputations(writer, reputations) do
    Enum.reduce(reputations, writer, fn {faction_id, amount}, w ->
      w
      |> PacketWriter.write_bits(faction_id, 14)
      |> PacketWriter.write_float32_bits(amount * 1.0)
    end)
  end

  # Money[16] (uint64): NexusForever Player.BuildCreatePacket puts each
  # currency's amount at index CurrencyType id - 1.
  defp write_money(writer, money) do
    Enum.reduce(1..16, writer, fn id, w ->
      PacketWriter.write_bits(w, Map.get(money, id, 0), 64)
    end)
  end

  # 512 uint16 supply satchel counts, by TradeskillMaterial id.
  defp write_tradeskill_materials(writer, counts) do
    counts = (counts || []) |> Enum.concat(List.duplicate(0, 512)) |> Enum.take(512)
    Enum.reduce(counts, writer, fn n, w -> PacketWriter.write_bits(w, min(n, 0xFFFF), 16) end)
  end

  # Write signed int32 using two's complement
  defp write_signed_int32(writer, value) when value < 0 do
    # Two's complement for negative numbers
    unsigned = :erlang.band(value, 0xFFFFFFFF)
    PacketWriter.write_bits(writer, unsigned, 32)
  end

  defp write_signed_int32(writer, value) do
    PacketWriter.write_bits(writer, value, 32)
  end

  @doc """
  Create a player create packet from character data, the inventory (items for
  `NetworkItem.write_item/2`, e.g. `NetworkItem.from_db/1`) and money by
  CurrencyType id.
  """
  @spec from_character(map(), [map()], map(), [{non_neg_integer(), number()}], [
          {non_neg_integer(), non_neg_integer()}
        ]) :: t()
  def from_character(character, inventory \\ [], money \\ %{}, reputations \\ [], entitlements \\ []) do
    %__MODULE__{
      xp: character.total_xp || 0,
      rest_bonus_xp: character.rest_bonus_xp || 0,
      item_proficiencies: item_proficiencies(Map.get(character, :class)),
      spec_index: character.active_spec || 0,
      faction_id: character.faction_id || 166,
      active_costume_index: character.active_costume_index || -1,
      inventory: inventory,
      money: money,
      reputations: reputations,
      bind_point_id: Map.get(character, :bind_point_id) || 0,
      # The key set the character chose (ClientSetInputKeySet; 0 = the client's defaults).
      input_key_set: Map.get(character, :input_key_set) || 0,
      entitlements: merge_entitlements(entitlements(character), entitlements)
    }
  end

  # The character's entitlements (NexusForever CharacterEntitlementManager):
  # ExtraBankSlots (27) is the number of bank bag slots bought.
  defp entitlements(character) do
    case Map.get(character, :bank_slots_bought) do
      count when is_integer(count) and count > 0 -> [{27, count}]
      _ -> []
    end
  end

  # The stored character entitlements win over the ones derived from character fields.
  defp merge_entitlements(derived, stored) do
    stored_ids = MapSet.new(stored, &elem(&1, 0))
    Enum.reject(derived, fn {id, _} -> MapSet.member?(stored_ids, id) end) ++ stored
  end

  # NexusForever Player.GetItemProficiencies: the Class table's
  # StartingItemProficiencies (Warrior 18: heavy armor and swords). Without it
  # the client marks the character's gear as unusable.
  defp item_proficiencies(class_id) do
    case BezgelorData.Store.get_class(class_id) do
      {:ok, class} -> Map.get(class, :startingItemProficiencies) || 0
      _ -> 0
    end
  end

  # NexusForever sends every stored item (except the Ability location) with
  # ItemUpdateReason.NoReason.
  defp write_inventory_items(writer, items) do
    Enum.reduce(items, writer, &NetworkItem.write_inventory_item(&2, &1, :no_reason))
  end
end
