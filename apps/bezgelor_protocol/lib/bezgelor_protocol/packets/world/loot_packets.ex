defmodule BezgelorProtocol.Packets.World.LootItem do
  @moduledoc """
  One loot entry (the client's `LootItem`, used by ServerLootNotify and
  ServerLootGrant). Not a packet: `write/2` appends it to a bit stream.

  Layout (bit-packed): LootUnitId 32, Type 32, ItemId 32, Amount 32,
  CanLoot 1, RequiresRoll 1, OnlyMasterLootable 1, Explosion 1, RollTime 32
  (ms), RandomCircuitData 64, RandomGlyphData 32, ItemQuality2Id 32,
  MasterListCount 32, then MasterListCount Identities (RealmId 14, Id 64).

  `type` is the LootItemType: 0 StaticItem, 1 AltTable, 2 Cash (item_id is
  then the CurrencyType id), 4 Spell, 5 CurrencyExchange, 6 VirtualItem,
  7 AdventureSpell (a LootSpell row), 8 AccountItem, 9 AccountCurrency.

  The client's loot manager (`player+0x7d90`, FUN_1405fe2f0) keys each entry
  by `loot_unit_id` (the PinataLoot unit's id), keeps its owner, builds the
  Item for StaticItem rows, sets its expiry to `roll_time` + now, puts it in
  the roll list when `requires_roll` (GameLib.GetLootRolls, LootRollUpdate)
  and in the master-loot list when `master_list` is non-empty
  (GameLib.GetMasterLoot, MasterLootUpdate). `can_loot` gates vacuum and
  walk-over pickup (FUN_1403a64f0); `explosion` set on the item also keeps it
  out of the vacuum.
  """

  alias BezgelorProtocol.PacketWriter

  @types %{
    static_item: 0,
    alt_table: 1,
    cash: 2,
    spell: 4,
    currency_exchange: 5,
    virtual_item: 6,
    adventure_spell: 7,
    account_item: 8,
    account_currency: 9
  }

  defstruct loot_unit_id: 0,
            type: 0,
            item_id: 0,
            amount: 1,
            can_loot: false,
            requires_roll: false,
            only_master_lootable: false,
            explosion: false,
            roll_time: 0,
            random_circuit_data: 0,
            random_glyph_data: 0,
            item_quality2_id: 0,
            master_list: []

  @type identity :: {realm_id :: non_neg_integer(), character_id :: non_neg_integer()}
  @type t :: %__MODULE__{
          loot_unit_id: non_neg_integer(),
          type: non_neg_integer() | atom(),
          item_id: non_neg_integer(),
          amount: non_neg_integer(),
          can_loot: boolean(),
          requires_roll: boolean(),
          only_master_lootable: boolean(),
          explosion: boolean(),
          roll_time: non_neg_integer(),
          random_circuit_data: non_neg_integer(),
          random_glyph_data: non_neg_integer(),
          item_quality2_id: non_neg_integer(),
          master_list: [identity()]
        }

  @doc "LootItemType ids by name."
  def types, do: @types

  @doc "The LootItemType id of a name (or an id)."
  def type_id(type) when is_integer(type), do: type
  def type_id(type) when is_atom(type), do: Map.fetch!(@types, type)

  @doc "Append a LootItem to the bit stream."
  @spec write(PacketWriter.t(), t()) :: PacketWriter.t()
  def write(writer, %__MODULE__{} = i) do
    writer =
      writer
      |> PacketWriter.write_bits(i.loot_unit_id, 32)
      |> PacketWriter.write_bits(type_id(i.type), 32)
      |> PacketWriter.write_bits(i.item_id, 32)
      |> PacketWriter.write_bits(i.amount, 32)
      |> PacketWriter.write_bits(bit(i.can_loot), 1)
      |> PacketWriter.write_bits(bit(i.requires_roll), 1)
      |> PacketWriter.write_bits(bit(i.only_master_lootable), 1)
      |> PacketWriter.write_bits(bit(i.explosion), 1)
      |> PacketWriter.write_bits(i.roll_time, 32)
      |> PacketWriter.write_bits(i.random_circuit_data, 64)
      |> PacketWriter.write_bits(i.random_glyph_data, 32)
      |> PacketWriter.write_bits(i.item_quality2_id, 32)
      |> PacketWriter.write_bits(length(i.master_list), 32)

    Enum.reduce(i.master_list, writer, fn {realm_id, character_id}, w ->
      w |> PacketWriter.write_bits(realm_id, 14) |> PacketWriter.write_bits(character_id, 64)
    end)
  end

  @doc false
  def bit(true), do: 1
  def bit(1), do: 1
  def bit(_), do: 0
end

defmodule BezgelorProtocol.Packets.World.ServerLootNotify do
  @moduledoc """
  ServerLootNotify (0x07F2): loot attached to an owner unit (a corpse, a
  chest). OwnerUnitId 32, ParentUnitId 32, Explosion 1, LootItemsCount 32,
  then the `LootItem`s.

  Client (FUN_1403daf90): registers every item with the loot manager (keyed by
  its LootUnitId, remembering the owner), looks up the owner unit, stores
  ParentUnitId on it (+0x36a8) and queues each item as a pinata bit on the
  owner (+0x3628). The owner "explodes" its queued bits (sound per item via
  LootPinataInfo, flight from the owner's position) at its death animation's
  loot event (anim event 0x5b, or at once when the animation has none), or at
  once when `explosion` is set (or the owner is a living harvest node).
  With `explosion` set the client also re-registers each item under a
  client-made id (0xC0000000 | counter), so the server can no longer refer to
  them: send explosion 0 for loot the server tracks.

  ClientLootItem for a PinataLoot unit uses the owner recorded here as its
  OwnerUnitId.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.LootItem

  defstruct owner_unit_id: 0, parent_unit_id: 0, explosion: false, items: []

  @impl true
  def opcode, do: :server_loot_notify

  @impl true
  def write(%__MODULE__{} = p, writer) do
    writer =
      writer
      |> PacketWriter.write_bits(p.owner_unit_id, 32)
      |> PacketWriter.write_bits(p.parent_unit_id, 32)
      |> PacketWriter.write_bits(LootItem.bit(p.explosion), 1)
      |> PacketWriter.write_bits(length(p.items), 32)

    {:ok, Enum.reduce(p.items, writer, &LootItem.write(&2, &1))}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerLootGrant do
  @moduledoc """
  ServerLootGrant (0x08A5): a looter took an item. OwnerUnitId 32,
  LooterUnitId 32, LootItem.

  Client (FUN_1403db050): fires `LootTakenBy` (LootConfirm greys the row with
  the taker's name, or drops it for the local player), removes the entry from
  the loot manager, floats the loot text, and then: when a unit with the
  item's LootUnitId exists (a PinataLoot entity) it fires `UnitDestroyed` and
  destroys that unit; otherwise it marks the owner's pinata bit with that id
  as taken. The item itself still arrives through the inventory/currency
  packets.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.LootItem

  defstruct owner_unit_id: 0, looter_unit_id: 0, item: %LootItem{}

  @impl true
  def opcode, do: :server_loot_grant

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.owner_unit_id, 32)
     |> PacketWriter.write_bits(p.looter_unit_id, 32)
     |> LootItem.write(p.item)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerLootRoll do
  @moduledoc """
  ServerLootRoll (0x08A2): a group member chose Need, Greed or Pass on an
  item. LootUnitId 32, RealmId 14, Id 64 (the roller's identity), ItemId 18,
  Action 32 (LootRollAction: 0 Need, 1 Greed, 2 Pass).

  Client (FUN_1403db510): resolves the roller's name from the identity (no
  event when it can't), fires `LootRollPassed` for Pass or `LootRollSelected`
  (bNeed = Action 0) otherwise; when the identity is the local player's it
  removes the item from its roll list, so the NeedVsGreed popup stops
  reappearing.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  @actions %{need: 0, greed: 1, pass: 2}

  defstruct loot_unit_id: 0, realm_id: 0, character_id: 0, item_id: 0, action: 0

  @impl true
  def opcode, do: :server_loot_roll

  @doc "LootRollAction ids."
  def actions, do: @actions

  @impl true
  def write(%__MODULE__{} = p, writer) do
    action = if is_atom(p.action), do: Map.fetch!(@actions, p.action), else: p.action

    {:ok,
     writer
     |> PacketWriter.write_bits(p.loot_unit_id, 32)
     |> PacketWriter.write_bits(p.realm_id, 14)
     |> PacketWriter.write_bits(p.character_id, 64)
     |> PacketWriter.write_bits(p.item_id, 18)
     |> PacketWriter.write_bits(action, 32)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerLootWinner do
  @moduledoc """
  ServerLootWinner (0x08A3): a roll is decided. LootUnitId 32, the winner's
  LootRoll (RealmId 14, Id 64, Value 32), ItemId 18, OtherRollsCount 32, then
  the other LootRolls.

  Client (FUN_1403db610):
    * each other roll fires `LootRoll` with its value; a Value above 100 is a
      Need roll (shown as Value - 100), otherwise Greed (see `roll_value/2`);
    * a winner identity of 0 fires `LootRollAllPassed`;
    * otherwise a winner Value of 0xFFFFFFFF takes the no-roll award branch
      (the item went to the winner without a roll), any other value fires
      `LootRollWon`, which carries no value (FUN_140428e40): the winner's
      number is shown only if their roll is also in the list;
    * then the item leaves the roll list.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  @no_roll 0xFFFFFFFF

  defstruct loot_unit_id: 0, winner: {0, 0, 0}, item_id: 0, other_rolls: []

  @type roll :: {realm_id :: non_neg_integer(), character_id :: non_neg_integer(), value :: non_neg_integer()}

  @impl true
  def opcode, do: :server_loot_winner

  @doc "The wire value of a roll: Need rolls are sent as roll + 100."
  @spec roll_value(:need | :greed, non_neg_integer()) :: non_neg_integer()
  def roll_value(:need, n), do: n + 100
  def roll_value(:greed, n), do: n

  @doc "The winner Value for an item awarded without a roll."
  def no_roll, do: @no_roll

  @impl true
  def write(%__MODULE__{} = p, writer) do
    writer =
      writer
      |> PacketWriter.write_bits(p.loot_unit_id, 32)
      |> write_roll(p.winner)
      |> PacketWriter.write_bits(p.item_id, 18)
      |> PacketWriter.write_bits(length(p.other_rolls), 32)

    {:ok, Enum.reduce(p.other_rolls, writer, &write_roll(&2, &1))}
  end

  defp write_roll(writer, {realm_id, character_id, value}) do
    writer
    |> PacketWriter.write_bits(realm_id, 14)
    |> PacketWriter.write_bits(character_id, 64)
    |> PacketWriter.write_bits(value, 32)
  end
end

defmodule BezgelorProtocol.Packets.World.ServerLootRemove do
  @moduledoc """
  ServerLootRemove (0x08A1): all loot of an owner unit is gone (e.g. the
  corpse despawned). OwnerUnitId 32.

  Client (FUN_1405ff100): removes every loot entry registered for that owner
  from the loot manager, the roll list and the master-loot list, and fires the
  roll/master-loot update events when those changed.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct owner_unit_id: 0

  @impl true
  def opcode, do: :server_loot_remove

  @impl true
  def write(%__MODULE__{} = p, writer),
    do: {:ok, PacketWriter.write_bits(writer, p.owner_unit_id, 32)}
end

defmodule BezgelorProtocol.Packets.World.ServerLootCanLoot do
  @moduledoc """
  ServerLootCanLoot (0x089F): the player may now loot an item (e.g. a roll
  or round-robin hold ended). LootUnitId 32.

  Client (FUN_1403db4a0): sets CanLoot on the loot manager's entry for that
  id (no-op when unknown).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct loot_unit_id: 0

  @impl true
  def opcode, do: :server_loot_can_loot

  @impl true
  def write(%__MODULE__{} = p, writer),
    do: {:ok, PacketWriter.write_bits(writer, p.loot_unit_id, 32)}
end

defmodule BezgelorProtocol.Packets.World.ServerLootNotification do
  @moduledoc """
  ServerLootNotification (0x08A6): someone else looted an item. LootUnitId
  32, ItemId 32, Amount 32, LooterUnitId 32, Type 32, RandomCircuitData 64,
  RandomGlyphData 32, ItemQuality2Id 32.

  Client (FUN_1403db1f0): ignored when LooterUnitId is the local player;
  otherwise builds the item from the loot manager's entry for LootUnitId (so
  the id must be known from an earlier ServerLootNotify) and fires
  `ChannelUpdate_Loot` with the looter (LootNotifications shows "X looted Y").
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.LootItem

  defstruct loot_unit_id: 0,
            item_id: 0,
            amount: 1,
            looter_unit_id: 0,
            type: 0,
            random_circuit_data: 0,
            random_glyph_data: 0,
            item_quality2_id: 0

  @impl true
  def opcode, do: :server_loot_notification

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.loot_unit_id, 32)
     |> PacketWriter.write_bits(p.item_id, 32)
     |> PacketWriter.write_bits(p.amount, 32)
     |> PacketWriter.write_bits(p.looter_unit_id, 32)
     |> PacketWriter.write_bits(LootItem.type_id(p.type), 32)
     |> PacketWriter.write_bits(p.random_circuit_data, 64)
     |> PacketWriter.write_bits(p.random_glyph_data, 32)
     |> PacketWriter.write_bits(p.item_quality2_id, 32)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerLootBindOnPickup do
  @moduledoc """
  ServerLootBindOnPickup (0x011C): looting this item while grouped needs a
  bind-on-pickup confirmation. Unused 32, LootUnitId 32.

  Client (FUN_14039cee0): builds the item from the loot manager's entry and
  fires `LootBindcheck` (LootConfirm lists it; its button sends ClientLootItem
  with Request 1).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct unused: 0, loot_unit_id: 0

  @impl true
  def opcode, do: :server_loot_bind_on_pickup

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.unused, 32)
     |> PacketWriter.write_bits(p.loot_unit_id, 32)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerUnitTagOwner do
  @moduledoc """
  ServerUnitTagOwner (0x093E; unnamed in NexusForever): who tagged a unit.
  UnitId 32, TagOwnerUnitId 32, GroupTagOwner 64 (a group id).

  Client (case 0x1403ed98f → FUN_14045bcd0, skipped for the local player's own
  unit): writes the unit's UnitTagOwner (+0x124) and GroupTagOwner (+0x128),
  clearing its tagged-by-me override when both are 0. `Unit:IsTagged` and
  `Unit:IsTaggedByMe` read them (tagged by me: owner is my unit, or the group
  id is my group's); Nameplates and TargetFrame grey out a unit tagged by
  someone else unless `Unit:IsSoftKill`. The same two fields are in
  ServerEntityCreate.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct unit_id: 0, tag_owner_unit_id: 0, group_tag_owner: 0

  @impl true
  def opcode, do: :server_unit_tag_owner

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.unit_id, 32)
     |> PacketWriter.write_bits(p.tag_owner_unit_id, 32)
     |> PacketWriter.write_bits(p.group_tag_owner, 64)}
  end
end
