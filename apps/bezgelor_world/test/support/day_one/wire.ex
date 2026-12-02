defmodule BezgelorWorld.DayOne.Wire do
  @moduledoc """
  The client messages the day-one bot sends, written the way the client's
  pack functions write them (bit-packed, no byte alignment), and the few
  server messages it reads. Layouts are the ones the handlers parse; each is
  noted with its fields.
  """

  import Bitwise

  alias BezgelorProtocol.{PacketReader, PacketWriter}

  # -- client messages --------------------------------------------------------------

  @doc "ClientCharacterCreate: CharacterCreationId u32, Name wide string, Path 3, customisation u32 count + labels + values, bones u32 count + floats."
  def character_create(creation_id, name, path) do
    PacketWriter.new()
    |> PacketWriter.write_uint32(creation_id)
    |> PacketWriter.write_wide_string(name)
    |> PacketWriter.write_bits(path, 3)
    |> PacketWriter.write_uint32(0)
    |> PacketWriter.write_uint32(0)
    |> PacketWriter.to_binary()
  end

  @doc "ClientCharacterSelect: CharacterId u64."
  def character_select(id), do: PacketWriter.new() |> PacketWriter.write_uint64(id) |> PacketWriter.to_binary()

  @doc "ClientEnteredWorld: the client finished loading (u16, the zone it thinks it's in)."
  def entered_world(zone_id), do: <<zone_id::little-16>>

  @doc "ClientVendorPurchase: VendorIndex u32, VendorItemQty u32."
  def vendor_purchase(index, quantity),
    do: PacketWriter.new() |> PacketWriter.write_uint32(index) |> PacketWriter.write_uint32(quantity) |> PacketWriter.to_binary()

  @doc "ClientPathExplorerProgressReport: PathMission 15, ExplorerNodeIndex 32 (the node the path action was made at)."
  def path_explorer_report(mission, index), do: bits([{mission, 15}, {index, 32}])

  @doc "ClientPathScientistRequestScanbot: scanbot profile id 32, a flag bit (the path action key held: 0)."
  def scientist_request_scanbot(profile \\ 1), do: bits([{profile, 32}, {0, 1}])

  @doc "ClientCastPathExplorerSearching: ClientSpellCastUniqueId 32, SearchRadiusBand 2, PathExplorerScavengerClue 14 (a dig)."
  def path_explorer_search(cast_id, clue), do: bits([{cast_id, 32}, {0, 2}, {clue, 14}])

  @doc "ClientPathSettlerImprovementBuildTier: PathSettlerImprovementGroup 14, Tier 32 (at the depot whose window is open)."
  def settler_build_tier(group, tier), do: bits([{group, 14}, {tier, 32}])

  @doc "ClientPurchaseFlightPath: count u32, then the TaxiRoute ids in travel order (u32 each)."
  def flight_path(route_ids), do: bits([{length(route_ids), 32} | Enum.map(route_ids, &{&1, 32})])

  @doc "ClientEntityInteract: UnitId u32, InteractionType 7 bits (TalkTo 0x25, Vendor 0x31, FlightPath 0x30)."
  def interact(unit, type \\ 0x25),
    do: PacketWriter.new() |> PacketWriter.write_uint32(unit) |> PacketWriter.write_bits(type, 7) |> PacketWriter.to_binary()

  @doc "ClientQuestAccept: ItemLocation (Location 9 bits, 300 = none; BagIndex u32), QuestId 15."
  def quest_accept(quest_id) do
    PacketWriter.new()
    |> PacketWriter.write_bits(300, 9)
    |> PacketWriter.write_uint32(0)
    |> PacketWriter.write_bits(quest_id, 15)
    |> PacketWriter.to_binary()
  end

  @doc "ClientQuestComplete: QuestId 15, RewardSelection 15, IsCommunicatorMsg 1."
  def quest_complete(quest_id, reward \\ 0, communicator \\ false) do
    PacketWriter.new()
    |> PacketWriter.write_bits(quest_id, 15)
    |> PacketWriter.write_bits(reward, 15)
    |> PacketWriter.write_bits(if(communicator, do: 1, else: 0), 1)
    |> PacketWriter.to_binary()
  end

  @doc "ClientCommunicatorAction: QuestId 15, Engaged 1."
  def communicator_action(quest_id, engaged \\ true),
    do: bits([{quest_id, 15}, {if(engaged, do: 1, else: 0), 1}])

  @doc "ClientActivateUnitCast: ClientCastId u32, UnitId u32."
  def activate_unit(cast_id, unit), do: <<cast_id::little-32, unit::little-32>>

  @doc "ClientSpellClientSideInteraction: the server's cast id u32, CSIResponse 3 bits (3 started, 1 success, 0 failure, 2 cancelled), base spell id + 1 (u32)."
  def csi_response(cast_id, response, base_plus_one) do
    PacketWriter.new()
    |> PacketWriter.write_uint32(cast_id)
    |> PacketWriter.write_bits(response, 3)
    |> PacketWriter.write_bits(base_plus_one, 32)
    |> PacketWriter.to_binary()
  end

  @doc "ClientActivateUnit (press F on a unit with no activate spell)."
  def activate_plain(unit), do: <<unit::little-32>>

  @doc "ClientVehicleBoard: the unit, seat type 3 (the first free seat), seat position 0."
  def vehicle_board(unit), do: bits([{unit, 32}, {3, 2}, {0, 3}])

  @doc "ClientCastSpell: ClientSpellCastUniqueId u32, BagIndex u16, TargetUnitId u32, ButtonPressed 1."
  def cast_spell(cast_id, bag_index, target, pressed \\ true) do
    PacketWriter.new()
    |> PacketWriter.write_uint32(cast_id)
    |> PacketWriter.write_uint16(bag_index)
    |> PacketWriter.write_uint32(target)
    |> PacketWriter.write_bits(if(pressed, do: 1, else: 0), 1)
    |> PacketWriter.to_binary()
  end

  @doc """
  ClientCastObjectiveAbility: ClientSpellCastUniqueId u32, Spell4Id 18 bits, TargetUnitId u32, Position
  (3 x float32: the point a ground-targeted spell is placed at; the bots place it at their feet).
  """
  def cast_objective_ability(cast_id, spell4_id, target, {x, y, z} \\ {0.0, 0.0, 0.0}) do
    PacketWriter.new()
    |> PacketWriter.write_uint32(cast_id)
    |> PacketWriter.write_bits(spell4_id, 18)
    |> PacketWriter.write_uint32(target)
    |> PacketWriter.write_float32(x / 1)
    |> PacketWriter.write_float32(y / 1)
    |> PacketWriter.write_float32(z / 1)
    |> PacketWriter.to_binary()
  end

  @doc "ClientEntitySelect: UnitId u32."
  def entity_select(unit), do: <<unit::little-32>>

  @doc "ClientCastDefaultAttack (the auto attack toggle byte)."
  def default_attack, do: <<1>>

  @doc "ClientEntityCommand: Time u32, count u32, SetPosition (5 bits = 2, Vector3, blend 1) and SetRotation (14)."
  def move(time, {x, y, z}, yaw \\ nil) do
    commands =
      [{2, {x, y, z}}] ++ if(yaw, do: [{14, {yaw, 0.0, 0.0}}], else: [])

    writer =
      PacketWriter.new()
      |> PacketWriter.write_uint32(time)
      |> PacketWriter.write_uint32(length(commands))

    commands
    |> Enum.reduce(writer, fn {id, v}, w ->
      w |> PacketWriter.write_bits(id, 5) |> PacketWriter.write_vector3(v) |> PacketWriter.write_bits(0, 1)
    end)
    |> PacketWriter.to_binary()
  end

  @doc "ClientZoneChange: PreviousZoneId 15, NewZoneId 15."
  def zone_change(previous, new), do: bits([{previous, 15}, {new, 15}])

  @doc "ClientChat (Say): channel 14 bits, chat id u64, wide string, format count 5, message id u16."
  def chat(text) do
    PacketWriter.new()
    |> PacketWriter.write_bits(1, 14)
    |> PacketWriter.write_uint64(0)
    |> PacketWriter.write_wide_string(text)
    |> PacketWriter.write_bits(0, 5)
    |> PacketWriter.write_uint16(0)
    |> PacketWriter.to_binary()
  end

  @doc "ClientItemMove: From (Location 9, BagIndex u32), To (Location 9, BagIndex u32). Equipped 0, Inventory 1."
  def item_move({from_loc, from_index}, {to_loc, to_index}) do
    PacketWriter.new()
    |> PacketWriter.write_bits(from_loc, 9)
    |> PacketWriter.write_uint32(from_index)
    |> PacketWriter.write_bits(to_loc, 9)
    |> PacketWriter.write_uint32(to_index)
    |> PacketWriter.to_binary()
  end

  @doc "ClientItemUse: CastingId u32, Location (9 bits, BagIndex u32; 1 = inventory), TargetUnitId u32, TargetLocation (none), Position 3 floats."
  def item_use(casting_id, slot, target) do
    PacketWriter.new()
    |> PacketWriter.write_uint32(casting_id)
    |> PacketWriter.write_bits(1, 9)
    |> PacketWriter.write_uint32(slot)
    |> PacketWriter.write_uint32(target)
    |> PacketWriter.write_bits(0, 9)
    |> PacketWriter.write_uint32(0)
    |> PacketWriter.write_float32(0.0)
    |> PacketWriter.write_float32(0.0)
    |> PacketWriter.write_float32(0.0)
    |> PacketWriter.flush_bits()
    |> PacketWriter.to_binary()
  end

  @doc "ClientItemDelete: ItemLocation (Location 9, BagIndex u32)."
  def item_delete({loc, index}),
    do: PacketWriter.new() |> PacketWriter.write_bits(loc, 9) |> PacketWriter.write_uint32(index) |> PacketWriter.to_binary()

  @doc "ClientSellItemToVendor: ItemLocation (Location 9, BagIndex u32), Quantity u32 (0: the whole stack)."
  def vendor_sell({loc, index}, quantity \\ 0) do
    PacketWriter.new()
    |> PacketWriter.write_bits(loc, 9)
    |> PacketWriter.write_uint32(index)
    |> PacketWriter.write_uint32(quantity)
    |> PacketWriter.to_binary()
  end

  @doc "ClientResurrectAccept: UnitId u32, ResurrectionType 7 bits (1 Wake Here), data u32 (0)."
  def resurrect_accept(unit, type \\ 1) do
    PacketWriter.new()
    |> PacketWriter.write_uint32(unit)
    |> PacketWriter.write_bits(type, 7)
    |> PacketWriter.write_bits(0, 32)
    |> PacketWriter.to_binary()
  end

  @doc "ClientRequestActionSetChanges: actions 4-bit count + u32 each, spec 3, tiers 5-bit count + (base 18, tier 8), AMPs 7-bit count + u16 each."
  def action_set_changes(actions, spec, tiers, amps) do
    writer = PacketWriter.write_bits(PacketWriter.new(), length(actions), 4)
    writer = Enum.reduce(actions, writer, &PacketWriter.write_uint32(&2, &1))
    writer = PacketWriter.write_bits(writer, spec, 3)
    writer = PacketWriter.write_bits(writer, length(tiers), 5)

    writer =
      Enum.reduce(tiers, writer, fn {base, tier}, w ->
        w |> PacketWriter.write_bits(base, 18) |> PacketWriter.write_bits(tier, 8)
      end)

    writer = PacketWriter.write_bits(writer, length(amps), 7)
    writer |> then(&Enum.reduce(amps, &1, fn amp, w -> PacketWriter.write_uint16(w, amp) end)) |> PacketWriter.to_binary()
  end

  @doc "Fields written back to back: [{value, bits}]."
  def bits(fields) do
    fields
    |> Enum.reduce(PacketWriter.new(), fn {v, w}, acc -> PacketWriter.write_bits(acc, v, w) end)
    |> PacketWriter.to_binary()
  end

  # -- server messages ----------------------------------------------------------------

  @doc "ServerCharacterCreate: CharacterId u64, WorldId u32, Result 3 (3 = CreateOk)."
  def character_created(<<id::little-64, world::little-32, rest::bits>>) do
    <<result_bits::8, _::bits>> = <<rest::bits, 0::8>>
    {id, world, result_bits &&& 0x7}
  end

  @doc "ServerQuestStateChange: QuestId 15, State u32 -> {quest, state}."
  def quest_state(data) do
    {:ok, quest, r} = PacketReader.read_bits(PacketReader.new(data), 15)
    {:ok, state, _} = PacketReader.read_uint32(r)
    {quest, state}
  end

  @doc "ServerQuestObjectiveUpdate: QuestId 15, ObjectiveIndex u32, Completed u32."
  def objective_update(data) do
    {:ok, quest, r} = PacketReader.read_bits(PacketReader.new(data), 15)
    {:ok, index, r} = PacketReader.read_uint32(r)
    {:ok, completed, _} = PacketReader.read_uint32(r)
    {quest, index, completed}
  end

  @doc "ServerExperienceGained -> {total gained, rest bonus, ExpReason}."
  def experience(data) do
    r = PacketReader.new(data)
    {:ok, total, r} = PacketReader.read_uint32(r)
    {:ok, rest, r} = PacketReader.read_uint32(r)
    {:ok, _signature, r} = PacketReader.read_uint32(r)
    {:ok, reason, _} = PacketReader.read_uint32(r)
    {total, rest, reason}
  end

  @doc "ServerEntityDeathState: UnitId u32 first."
  def death_unit(<<unit::little-32, _::bits>>), do: unit

  @doc "ServerEntityDestroy: UnitId u32 first."
  def destroyed_unit(<<unit::little-32, _::bits>>), do: unit

  @doc "ServerLootNotify -> {owner, [%{id, type, item_id, amount, can_loot}]}."
  def loot_notify(data) do
    r = PacketReader.new(data)
    {:ok, owner, r} = PacketReader.read_bits(r, 32)
    {:ok, _parent, r} = PacketReader.read_bits(r, 32)
    {:ok, _explosion, r} = PacketReader.read_bits(r, 1)
    {:ok, count, r} = PacketReader.read_bits(r, 32)

    {items, _} =
      Enum.map_reduce(1..count//1, r, fn _, r ->
        {:ok, id, r} = PacketReader.read_bits(r, 32)
        {:ok, type, r} = PacketReader.read_bits(r, 32)
        {:ok, item_id, r} = PacketReader.read_bits(r, 32)
        {:ok, amount, r} = PacketReader.read_bits(r, 32)
        {:ok, can_loot, r} = PacketReader.read_bits(r, 1)
        {:ok, _requires_roll, r} = PacketReader.read_bits(r, 1)
        {:ok, _flags, r} = PacketReader.read_bits(r, 2)
        {:ok, _rest, r} = PacketReader.read_bits(r, 32 + 64 + 32 + 32)
        {:ok, masters, r} = PacketReader.read_bits(r, 32)
        r = if masters > 0, do: elem(PacketReader.read_bits(r, 78 * masters), 2), else: r
        {%{id: id, type: type, item_id: item_id, amount: amount, can_loot: can_loot == 1}, r}
      end)

    {owner, items}
  end

  @doc "ServerCastResult / ServerSpellStart client cast id (u32 first)."
  def cast_id(<<id::little-32, _::bits>>), do: id

  @doc """
  ServerSpellGo -> {server cast id, the unit ids it hit}: server_unique_id u32, ignore_cooldown 1,
  primary destination (3 floats), then count(8) TargetInfo (`BezgelorProtocol.Packets.World.SpellTargetInfo`:
  unit u32, ndx 8, flags 8, instance count 16, combat result 4, count(8) EffectInfo of spell effect 19,
  unique id u32, delay u32, time remaining u32, info type 2, then a SpellEffectResult when the type is 1,
  else one bit). Units after an effect result with additional results (the server writes none) are not
  read: the list holds the units up to there.
  """
  def spell_go(data) do
    with {:ok, server_id, r} <- PacketReader.read_uint32(PacketReader.new(data)),
         {:ok, _cooldown_and_destination, r} <- PacketReader.read_bits(r, 1 + 96),
         {:ok, count, r} <- PacketReader.read_bits(r, 8) do
      {server_id, read_targets(r, count, [])}
    else
      _ -> {nil, []}
    end
  end

  defp read_targets(_r, 0, acc), do: Enum.reverse(acc)

  defp read_targets(r, n, acc) do
    with {:ok, unit, r} <- PacketReader.read_uint32(r),
         {:ok, _ndx_flags_instances_result, r} <- PacketReader.read_bits(r, 8 + 8 + 16 + 4),
         {:ok, effects, r} <- PacketReader.read_bits(r, 8) do
      case skip_effects(r, effects) do
        {:ok, r} -> read_targets(r, n - 1, [unit | acc])
        _ -> Enum.reverse([unit | acc])
      end
    else
      _ -> Enum.reverse(acc)
    end
  end

  defp skip_effects(r, 0), do: {:ok, r}

  defp skip_effects(r, n) do
    with {:ok, _ids_and_times, r} <- PacketReader.read_bits(r, 19 + 32 + 32 + 32),
         {:ok, info_type, r} <- PacketReader.read_bits(r, 2),
         {:ok, r} <- skip_effect_info(r, info_type) do
      skip_effects(r, n - 1)
    end
  end

  # SpellEffectResult: seven u32 amounts, killed 1, combat result 4, damage type 3, count(8) more.
  defp skip_effect_info(r, 1) do
    with {:ok, _amounts, r} <- PacketReader.read_bits(r, 7 * 32 + 1 + 4 + 3),
         {:ok, 0, r} <- PacketReader.read_bits(r, 8) do
      {:ok, r}
    else
      _ -> :error
    end
  end

  defp skip_effect_info(r, _type) do
    with {:ok, _bit, r} <- PacketReader.read_bits(r, 1), do: {:ok, r}
  end

  @doc "ServerActionSet: Spec 3, Unlocked 2, Result 6, count 6, slots (Type 4, Location 9, Index u32, Object u32); abilities are Type 4."
  def action_set(data) do
    r = PacketReader.new(data)
    {:ok, spec, r} = PacketReader.read_bits(r, 3)
    {:ok, unlocked, r} = PacketReader.read_bits(r, 2)
    {:ok, result, r} = PacketReader.read_bits(r, 6)
    {:ok, count, r} = PacketReader.read_bits(r, 6)

    {slots, _} =
      Enum.map_reduce(0..(count - 1)//1, r, fn slot, r ->
        {:ok, type, r} = PacketReader.read_bits(r, 4)
        {:ok, _location, r} = PacketReader.read_bits(r, 9)
        {:ok, _index, r} = PacketReader.read_uint32(r)
        {:ok, object, r} = PacketReader.read_uint32(r)
        {{slot, type, object}, r}
      end)

    %{spec: spec, unlocked: unlocked, result: result, abilities: for({slot, 4, id} <- slots, id != 0, do: {slot, id})}
  end

  @doc "ServerChat text (the system replies to GM commands), best effort."
  def chat_text(data) do
    # ServerChat: channel(14), chat id(64), GM(1), self(1), auto(1), unit(32),
    # sender (wide string), realm (wide string), presence(3), text (wide string) ...
    try do
      r = PacketReader.new(data)
      {:ok, _channel, r} = PacketReader.read_bits(r, 14)
      {:ok, _chat_id, r} = PacketReader.read_bits(r, 64)
      {:ok, _flags, r} = PacketReader.read_bits(r, 3)
      {:ok, _unit, r} = PacketReader.read_bits(r, 32)
      {:ok, _from, r} = PacketReader.read_wide_string(r)
      {:ok, _realm, r} = PacketReader.read_wide_string(r)
      {:ok, _presence, r} = PacketReader.read_bits(r, 3)
      {:ok, text, _} = PacketReader.read_wide_string(r)
      text
    rescue
      _ -> nil
    catch
      _, _ -> nil
    end
  end
end
