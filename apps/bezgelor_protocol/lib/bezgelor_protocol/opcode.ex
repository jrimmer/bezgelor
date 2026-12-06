defmodule BezgelorProtocol.Opcode do
  @moduledoc """
  WildStar game message opcodes.

  ## Overview

  Opcodes are 16-bit identifiers for packet types. Values come from
  `BezgelorProtocol.Opcode.Table`, which is generated from NexusForever's
  `GameMessageOpcode` enum by `tools/gen_opcodes.py`. Never hand-edit opcode
  values; regenerate the table instead.

  Canonical atoms are the snake_cased NexusForever names
  (`ServerSpellStart` -> `:server_spell_start`). A small set of legacy atom
  names used by existing packet modules are accepted as aliases.

  Where we named a message before NexusForever did, or kept a name it has
  since changed, our atom stays canonical and NexusForever's is an alias, so
  regenerating the table never changes the atom `from_integer/1` returns for
  a number. A number with two canonical atoms is a compile error until one
  is made an alias of the other (or listed in `@preferred`).

  Atoms that are neither canonical nor aliases are unknown: `fetch/1`
  returns `:error` and `to_integer/1` raises.

  ## Usage

      iex> Opcode.to_integer(:server_hello)
      3

      iex> Opcode.from_integer(0x0003)
      {:ok, :server_hello}
  """

  alias BezgelorProtocol.Opcode.Table

  # Legacy atom => canonical atom. Only names whose value already matched
  # NexusForever and whose packet is the same message belong here.
  @aliases %{
    client_state: :state,
    client_hello_auth_realm: :client_hello_auth,
    server_auth_accepted_realm: :server_auth_accepted,
    server_auth_denied_realm: :server_auth_denied,
    server_reward_property_set: :server_premium_rewards,
    server_account_currency_set: :server_account_currencies,
    client_unknown_0x0269: :client_credd_exchange_info_request,
    client_unknown_0x07CC: :client_reward_rotations_request_update,
    client_unknown_0x00D5: :client_combat_options,
    client_unknown_0x0635: :server0635,
    server_world_enter: :server_change_world,
    server_housing_neighbors: :server_housing_neighbours,
    server_achievement_list: :server_achievement_init,
    server_quest_list: :server_quest_init,
    server_cinematic_actor_attach: :server_cinematic_camera_attach,
    server_cinematic_transition: :server_cinematic_camera,
    server_cinematic_visual_effect: :server_cinematic_visual_effect_add,
    server_cinematic_transition_duration_set: :server_cinematic_scale_transition,
    server_cinematic_scene: :server_cinematic_flags,
    server_cinematic_actor: :server_cinematic_actor_add,
    server_cinematic_show_animate: :server_cinematic_start,
    # NexusForever's names for messages we named first (@extra) or under a name it has
    # since changed (@renamed). Ours stay canonical: packets, handlers and tests use them.
    server_item_trade_partners: :server_item_modified,
    client_item_repair: :client_repair_items,
    server_item_repair_completed: :server_repair_completed,
    server_item_durability: :server_item_durability_update,
    server_unlock_mount_notification: :server_unlock_mount,
    client_item_loot: :client_item_use_loot_bag,
    bi0635: :server0635
  }

  # Opcodes observed from the client that NexusForever doesn't name: {atom, value, name}.
  @extra [
    {:client_unknown_0x00FB, 0x00FB, "ClientUnknown0x00FB"},
    # A creature evaded: its unit and the reason (ServerUnitEvaded).
    {:server_unit_evaded, 0x0897, "ServerUnitEvaded"},
    # Flight-path taxis, from the client (docs/research/2026-10-10-taxis.md):
    # Unit:PurchaseFlightPath's message and the unlocked-node add/clear
    # messages next to ServerFlightPathUpdate (0x0188).
    {:client_purchase_flight_path, 0x00FF, "ClientPurchaseFlightPath"},
    {:server_flight_path_add, 0x0186, "ServerFlightPathAdd"},
    {:server_flight_path_clear, 0x0187, "ServerFlightPathClear"},
    # The taxi's landing sound (UnitVehicle.soundEventIdLanding of the player's taxi).
    {:server_taxi_landing, 0x083A, "ServerTaxiLanding"},
    # Boarding a vehicle unit: the client's "Vehicle" activation (0x14039e260) sends the unit
    # and a seat (BezgelorWorld.Zone.VehicleSeats).
    {:client_vehicle_board, 0x01B0, "ClientVehicleBoard"},
    # The characters an item may still be traded to, and for how long.
    {:server_item_modified, 0x007E, "ServerItemModified"},
    # Services (docs/research/2026-10-11-services.md), from the client's pack and
    # unpack functions: the repair request (Global RepairItemVendor /
    # RepairAllItemsVendor, three u64), its confirmation (RepairItemCompleted),
    # the bind point the player is bound to (sets GameLib.HasBindPoint) and an
    # item's new durability (ItemDurabilityUpdate).
    {:client_repair_items, 0x014C, "ClientRepairItems"},
    {:server_repair_completed, 0x014D, "ServerRepairCompleted"},
    {:server_bind_point, 0x016D, "ServerBindPoint"},
    # A unit's two flag words, sent right after its creation (docs/research/2026-10-21-dead-pose.md).
    {:server_unit_flags, 0x0889, "ServerUnitFlags"},
    {:server_item_durability_update, 0x01A7, "ServerItemDurabilityUpdate"},
    # The inlaid AMPs a character has unlocked (docs/research/2026-10-11-amps.md).
    {:server_unlocked_amps, 0x019C, "ServerUnlockedAmps"},
    # The client's "creature became aware" cue (ServerUnitAware).
    {:server_unit_aware, 0x0879, "ServerUnitAware"},
    # Housing neighbours (docs/research/2026-10-11-housing.md), from the client's
    # sender HousingLib.NeighborInviteByName (residence identity + name). The answer,
    # NeighborInviteAccept/Decline (1 bit), is NexusForever's
    # ClientHousingNeighbourInviteResponse at 0x0513.
    {:client_housing_neighbour_invite, 0x0512, "ClientHousingNeighbourInvite"},
    # Storefront (docs/research/2026-10-12-storefront.md), named from the shape of
    # the client's functions and the Lua events it raises: the history request
    # (StorefrontLib.RequestHistory), and the store error, purchase result and
    # purchase history messages.
    {:client_storefront_request_history, 0x082E, "ClientStorefrontRequestHistory"},
    {:server_store_error, 0x098A, "ServerStoreError"},
    {:server_store_purchase_offer_result, 0x098C, "ServerStorePurchaseOfferResult"},
    {:server_store_purchase_history, 0x098E, "ServerStorePurchaseHistory"},
    # A unit's stealth state (unit id, 1 bit): the client's handler calls the unit's SetStealth
    # (see Packets.World.ServerUnitStealth).
    {:server_unit_stealth, 0x08F5, "ServerUnitStealth"},
    # A pet command button of the pet bar (ActionBarShortcutSet shortcut type 11): two u32, the
    # client's pack function 0x14007ec70 (the name is ours; it sits between ServerPendingWorldRemoval
    # 0x0689 and ServerPetCustomisationFailed 0x068B in the client's alphabetical message ids).
    {:client_pet_command, 0x068A, "ClientPetCommand"},
    # The same two u32 (ShortcutSet slot, button index), sent for a shortcut of type 12 (the pet bar
    # set 299's commands) where type 11 sends 0x068A: registered beside it with the same pack
    # function. The name is ours.
    {:client_pet_bar_command, 0x0073, "ClientPetBarCommand"},
    # The falling damage the client worked out on landing, a share of the maximum health
    # (Packets.World.ClientFallingDamage). The name is ours.
    {:client_falling_damage, 0x00FB, "ClientFallingDamage"},
    # The player is under the world's floor, or no longer (Packets.World.ClientFellBelowFloor). The
    # name is ours.
    {:client_fell_below_floor, 0x00FC, "ClientFellBelowFloor"},
    # Who tagged a unit (see Packets.World.ServerUnitTagOwner).
    {:server_unit_tag_owner, 0x093E, "ServerUnitTagOwner"}
  ]

  # Names NexusForever has since changed, kept because our packets, handlers and tests
  # use them. Its newer name for each is an alias of ours (see @aliases).
  @renamed [
    {:server_unlock_mount, 0x0129, "ServerUnlockMount"},
    {:client_item_use_loot_bag, 0x015E, "ClientItemUseLootBag"},
    {:server0635, 0x0635, "Server0635"}
  ]

  # NexusForever has two names for 0x07DF; prefer the one our code uses.
  @preferred %{0x07DF => :client_realm_select}

  @entries Table.entries() ++ @extra ++ @renamed

  @opcode_map Map.new(@entries, fn {atom, value, _} -> {atom, value} end)
  @names Map.new(@entries, fn {atom, _, name} -> {atom, name} end)
  @reverse_map @entries
               |> Enum.reverse()
               |> Map.new(fn {atom, value, _} -> {value, Map.get(@aliases, atom, atom)} end)
               |> Map.merge(@preferred)
  @canonical @opcode_map |> Map.keys() |> Enum.reject(&Map.has_key?(@aliases, &1))

  for {legacy, canonical} <- @aliases do
    unless Map.has_key?(@opcode_map, canonical) do
      raise CompileError, description: "alias #{legacy} -> unknown opcode #{canonical}"
    end
  end

  # A number must have one canonical atom, or from_integer/1 would pick one by table order
  # (and a regenerated table could silently change it).
  for {value, entries} <- Enum.group_by(@entries, &elem(&1, 1)),
      atoms <- [entries |> Enum.map(&Map.get(@aliases, elem(&1, 0), elem(&1, 0))) |> Enum.uniq()],
      length(atoms) > 1 and not Map.has_key?(@preferred, value) do
    raise CompileError,
      description:
        "opcode 0x#{value |> Integer.to_string(16) |> String.pad_leading(4, "0")} has " <>
          "several names (#{Enum.join(atoms, ", ")}): make one an alias of the other in " <>
          "@aliases, or list the number in @preferred"
  end

  @type t :: atom()

  @doc "Resolve an alias to its canonical atom. Unknown atoms are returned unchanged."
  @spec canonical(t()) :: t()
  def canonical(opcode) when is_atom(opcode), do: Map.get(@aliases, opcode, opcode)

  @doc "Is this atom a real (NexusForever-known) opcode or alias?"
  @spec known?(t()) :: boolean()
  def known?(opcode) when is_atom(opcode), do: Map.has_key?(@opcode_map, canonical(opcode))

  @doc "Look up the integer value for an opcode atom."
  @spec fetch(t()) :: {:ok, non_neg_integer()} | :error
  def fetch(opcode) when is_atom(opcode), do: Map.fetch(@opcode_map, canonical(opcode))

  @doc "Convert opcode atom to integer value. Raises for unknown opcodes."
  @spec to_integer(t()) :: non_neg_integer()
  def to_integer(opcode) when is_atom(opcode) do
    case fetch(opcode) do
      {:ok, value} ->
        value

      :error ->
        raise ArgumentError, "unknown opcode #{inspect(opcode)} (not in NexusForever table)"
    end
  end

  @doc "Convert integer to canonical opcode atom."
  @spec from_integer(non_neg_integer()) :: {:ok, t()} | {:error, :unknown_opcode}
  def from_integer(value) when is_integer(value) do
    case Map.fetch(@reverse_map, value) do
      {:ok, opcode} -> {:ok, opcode}
      :error -> {:error, :unknown_opcode}
    end
  end

  @doc "Get human-readable name for an opcode atom or integer."
  @spec name(t() | non_neg_integer()) :: String.t()
  def name(opcode) when is_atom(opcode) do
    Map.get(@names, canonical(opcode), Atom.to_string(opcode))
  end

  def name(value) when is_integer(value) do
    case from_integer(value) do
      {:ok, atom} -> name(atom)
      _ -> "Unknown(0x#{value |> Integer.to_string(16) |> String.pad_leading(4, "0")})"
    end
  end

  @doc "List all canonical opcodes."
  @spec all() :: [t()]
  def all, do: @canonical
end
