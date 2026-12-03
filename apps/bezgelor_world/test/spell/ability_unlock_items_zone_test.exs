defmodule BezgelorWorld.Spell.AbilityUnlockItemsZoneTest do
  @moduledoc """
  The Ability Tier Point Unlock and AMP Power Upgrade items through the path a game client
  takes: ClientItemUse bytes into `ItemUseHandler`, the cast run by a real zone instance, the
  packets the zone sends the player and the action set state it keeps.

  Ability Tier Point Unlock (Item2 41262) casts Spell4 67478: GiveAbilityPointsToPlayer
  (effect 78), one bonus tier point. AMP Power Upgrade (Item2 41261) casts Spell4 67476:
  GiveAugmentPowerToPlayer (effect 128), one bonus AMP power.
  """
  use BezgelorDb.DataCase

  alias BezgelorCore.{Entity, EntityId}
  alias BezgelorDb.{Accounts, Characters, Realms, Repo}
  alias BezgelorDb.Schema.InventoryItem
  alias BezgelorProtocol.{PacketReader, PacketWriter}
  alias BezgelorWorld.Ability.Persistence
  alias BezgelorWorld.Handler.ItemUseHandler
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  @tier_point_unlock 41_262
  @amp_power_upgrade 41_261

  setup do
    {:ok, account} =
      Accounts.create_account("unlock#{System.unique_integer([:positive])}@test.com", "password123")

    realm =
      List.first(Realms.list_realms()) ||
        elem(Realms.create_realm(%{name: "UnlockRealm", address: "127.0.0.1", port: 24000, type: :pve}), 1)

    {:ok, character} =
      Characters.create_character(account.id, %{
        realm_id: realm.id,
        name: "Unlocker#{System.unique_integer([:positive])}",
        sex: 0,
        race: 1,
        class: 1,
        faction_id: 167,
        world_id: 426,
        world_zone_id: 1,
        level: 20
      })

    for {item_id, slot} <- [{@tier_point_unlock, 0}, {@amp_power_upgrade, 1}] do
      {:ok, _item} =
        %InventoryItem{}
        |> InventoryItem.changeset(%{
          character_id: character.id,
          item_id: item_id,
          container_type: :bag,
          bag_index: 0,
          slot: slot,
          quantity: 20,
          max_stack: 99
        })
        |> Repo.insert()
    end

    on_exit(fn -> Persistence.reset(character.id) end)
    {:ok, character: character}
  end

  # Enters a fresh zone instance with the character's saved action set state.
  defp enter(character) do
    world_id = 950_000 + System.unique_integer([:positive])
    {:ok, _} = InstanceSupervisor.start_instance(world_id, 1, %{id: world_id, name: "Test"})
    on_exit(fn -> InstanceSupervisor.stop_instance(world_id, 1) end)

    guid = EntityId.player(character.id)
    entity = %Entity{guid: guid, type: :player, name: character.name, level: 20, position: {0.0, 0.0, 0.0}}
    :ok = Instance.enter({world_id, 1}, entity, Map.put(character, :appearance, nil), fake_connection())

    %{session_data: %{character_id: character.id, world_id: world_id, instance_id: 1, entity_guid: guid}}
  end

  # Forwards every packet the zone sends the player to the test.
  defp fake_connection do
    test = self()

    spawn_link(fn ->
      loop = fn loop ->
        receive do
          {:"$gen_cast", {:send_packet, opcode, data}} -> send(test, {:sent, opcode, data})
        end

        loop.(loop)
      end

      loop.(loop)
    end)
  end

  # ClientItemUse of the item in bag slot `slot`: CastingId, Location, TargetUnitId, TargetLocation, Position.
  defp use_item(state, slot, casting_id) do
    packet =
      PacketWriter.new()
      |> PacketWriter.write_uint32(casting_id)
      |> PacketWriter.write_bits(1, 9)
      |> PacketWriter.write_uint32(slot)
      |> PacketWriter.write_uint32(0)
      |> PacketWriter.write_bits(0, 9)
      |> PacketWriter.write_uint32(0)
      |> PacketWriter.write_float32(0.0)
      |> PacketWriter.write_float32(0.0)
      |> PacketWriter.write_float32(0.0)
      |> PacketWriter.flush_bits()
      |> PacketWriter.to_binary()

    ItemUseHandler.handle(packet, state)
  end

  defp collect(ms) do
    until = System.monotonic_time(:millisecond) + ms

    Stream.repeatedly(fn ->
      receive do
        {:sent, op, data} -> {op, data}
      after
        max(until - System.monotonic_time(:millisecond), 0) -> :done
      end
    end)
    |> Enum.take_while(&(&1 != :done))
  end

  defp drain, do: collect(300)

  defp amp_power_updates(sent) do
    for {:server_amp_power_update, data} <- sent do
      {:ok, value, _} = PacketReader.read_bits(PacketReader.new(data), 16)
      value
    end
  end

  defp ability_points(sent) do
    for {:server_ability_points, data} <- sent do
      r = PacketReader.new(data)
      {:ok, available, r} = PacketReader.read_uint32(r)
      {:ok, total, _} = PacketReader.read_uint32(r)
      {available, total}
    end
  end

  defp cast_results(sent), do: for({:server_spell_cast_result, data} <- sent, do: data)

  defp quantity(character, item_id),
    do: Repo.get_by!(InventoryItem, character_id: character.id, item_id: item_id).quantity

  test "Ability Tier Point Unlock gives one bonus tier point and tells the client", %{character: character} do
    state = enter(character)
    drain()

    assert {:ok, _} = use_item(state, 0, 101)
    sent = collect(1_500)

    assert cast_results(sent) == []
    assert [{_available, total}] = ability_points(sent)
    assert total == BezgelorData.Abilities.tier_points(20) + 1
    assert Persistence.load(character).bonus_tier_points == 1
    assert quantity(character, @tier_point_unlock) == 19
  end

  test "AMP Power Upgrade gives one bonus AMP power and tells the client", %{character: character} do
    state = enter(character)
    drain()

    assert {:ok, _} = use_item(state, 1, 102)
    sent = collect(1_500)

    assert cast_results(sent) == []
    assert amp_power_updates(sent) == [1]
    assert Persistence.load(character).bonus_power == 1
    assert quantity(character, @amp_power_upgrade) == 19
  end
end
