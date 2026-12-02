defmodule BezgelorWorld.Spell.FoodBuffZoneTest do
  @moduledoc """
  Crafted food through the path a game client takes (`food_buff_test.exs` drives
  `Spell.Caster` directly): ClientItemUse bytes into `ItemUseHandler`, the cast run by a
  real zone instance on its own timers, and the packets the zone sends the eater's
  connection.

  Smoked Cubacon (Item2 18489) casts the 6 s channel Spell4 82357; when its last pulse
  executes the eater casts Spell4 34816 on itself, and the client builds the buff from that
  cast's ServerSpellStart and the effect entries its ServerSpellGo lists for the eater
  (TimeRemaining 1,800,000 ms on both UnitPropertyModifier rows, 69347 and 69348). A meal
  the eater walks away from is interrupted and gives none.
  """
  use BezgelorDb.DataCase

  alias BezgelorCore.{Entity, EntityId}
  alias BezgelorDb.{Accounts, Characters, Realms, Repo}
  alias BezgelorDb.Schema.InventoryItem
  alias BezgelorProtocol.{PacketReader, PacketWriter}
  alias BezgelorWorld.Handler.ItemUseHandler
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  @cubacon 18489
  @food_spell 82357
  @buff_spell 34816
  @buff_effects [69347, 69348]
  @thirty_minutes 1_800_000

  setup do
    {:ok, account} =
      Accounts.create_account("food#{System.unique_integer([:positive])}@test.com", "password123")

    realm =
      List.first(Realms.list_realms()) ||
        elem(
          Realms.create_realm(%{
            name: "FoodRealm",
            address: "127.0.0.1",
            port: 24000,
            type: :pve
          }),
          1
        )

    {:ok, character} =
      Characters.create_character(account.id, %{
        realm_id: realm.id,
        name: "Fooduser#{System.unique_integer([:positive])}",
        sex: 0,
        race: 1,
        class: 1,
        faction_id: 167,
        world_id: 426,
        world_zone_id: 1
      })

    {:ok, _item} =
      %InventoryItem{}
      |> InventoryItem.changeset(%{
        character_id: character.id,
        item_id: @cubacon,
        container_type: :bag,
        bag_index: 0,
        slot: 0,
        quantity: 5,
        max_stack: 20
      })
      |> Repo.insert()

    world_id = 950_000 + System.unique_integer([:positive])
    {:ok, _} = InstanceSupervisor.start_instance(world_id, 1, %{id: world_id, name: "Test"})
    on_exit(fn -> InstanceSupervisor.stop_instance(world_id, 1) end)

    guid = EntityId.player(character.id)

    entity = %Entity{
      guid: guid,
      type: :player,
      name: character.name,
      level: 10,
      position: {0.0, 0.0, 0.0}
    }

    :ok =
      Instance.enter(
        {world_id, 1},
        entity,
        Map.put(character, :appearance, nil),
        fake_connection()
      )

    state = %{
      session_data: %{
        character_id: character.id,
        world_id: world_id,
        instance_id: 1,
        entity_guid: guid
      }
    }

    {:ok, state: state, zone: {world_id, 1}, guid: guid}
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

  # ClientItemUse: CastingId, Location, TargetUnitId, TargetLocation, Position.
  defp eat(state, casting_id) do
    packet =
      PacketWriter.new()
      |> PacketWriter.write_uint32(casting_id)
      |> PacketWriter.write_bits(1, 9)
      |> PacketWriter.write_uint32(0)
      |> PacketWriter.write_uint32(0)
      |> PacketWriter.write_bits(0, 9)
      |> PacketWriter.write_uint32(0)
      |> PacketWriter.write_float32(0.0)
      |> PacketWriter.write_float32(0.0)
      |> PacketWriter.write_float32(0.0)
      |> PacketWriter.flush_bits()
      |> PacketWriter.to_binary()

    assert {:ok, _state} = ItemUseHandler.handle(packet, state)
  end

  # The packets sent to the player within `ms`.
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

  defp bits(reader, n) do
    {:ok, value, reader} = PacketReader.read_bits(reader, n)
    {value, reader}
  end

  # ServerSpellStart: cast id, spell4 (18 bits), root, parent, caster id.
  defp starts(sent) do
    for {:server_spell_start, data} <- sent do
      r = PacketReader.new(data)
      {cast_id, r} = bits(r, 32)
      {spell4, r} = bits(r, 18)
      {_root, r} = bits(r, 18)
      {_parent, r} = bits(r, 18)
      {caster, _r} = bits(r, 32)
      %{cast_id: cast_id, spell4: spell4, caster: caster}
    end
  end

  # ServerSpellGo: cast id and, per target, the unit and its effect entries
  # ({spell4_effect_id, time_remaining}); see `SpellTargetInfo`.
  defp go(data) do
    r = PacketReader.new(data)
    {cast_id, r} = bits(r, 32)
    {_ignore_cooldown, r} = bits(r, 1)
    {_destination, r} = bits(r, 96)
    {count, r} = bits(r, 8)

    {targets, _r} =
      Enum.map_reduce(List.duplicate(nil, count), r, fn _, r ->
        {unit, r} = bits(r, 32)
        {_ndx_flags_count_result, r} = bits(r, 8 + 8 + 16 + 4)
        {effects, r} = bits(r, 8)

        {effects, r} =
          Enum.map_reduce(List.duplicate(nil, effects), r, fn _, r ->
            {effect_id, r} = bits(r, 19)
            {_unique_and_delay, r} = bits(r, 64)
            {remaining, r} = bits(r, 32)
            {info_type, r} = bits(r, 2)
            # info type 1 carries a SpellEffectResult (7 uint32, 1 + 4 + 3 bits, a count byte)
            {_, r} = if info_type == 1, do: bits(r, 7 * 32 + 16), else: bits(r, 1)
            {{effect_id, remaining}, r}
          end)

        {{unit, effects}, r}
      end)

    {cast_id, targets}
  end

  defp gos(sent), do: for({:server_spell_go, data} <- sent, do: go(data))

  test "a whole meal sends the eater the buff's start and its 30 minute effects", ctx do
    eat(ctx.state, 77)
    sent = collect(7_500)

    assert Enum.any?(starts(sent), &(&1.spell4 == @food_spell))

    assert [%{cast_id: buff_cast, caster: caster}] =
             Enum.filter(starts(sent), &(&1.spell4 == @buff_spell))

    assert caster == ctx.guid

    assert [{^buff_cast, [{unit, effects}]}] = Enum.filter(gos(sent), &(elem(&1, 0) == buff_cast))
    assert unit == ctx.guid
    assert Enum.sort(effects) == Enum.map(@buff_effects, &{&1, @thirty_minutes})
  end

  test "a meal the eater walks away from is interrupted and sends no buff", ctx do
    eat(ctx.state, 78)
    early = collect(2_000)
    for x <- 1..5, do: Instance.player_moved(ctx.zone, ctx.guid, {x * 1.0, 0.0, 0.0}, nil)
    sent = early ++ collect(5_500)

    assert Enum.any?(sent, &match?({:server_spell_interrupted1, _}, &1))
    refute Enum.any?(starts(sent), &(&1.spell4 == @buff_spell))
  end
end
