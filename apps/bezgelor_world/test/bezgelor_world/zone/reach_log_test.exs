defmodule BezgelorWorld.Zone.ReachLogTest do
  @moduledoc """
  bez-8ta3: the server logs, and never refuses, a use of a unit from farther than the client would
  offer it (`BezgelorWorld.Zone.ReachLog`). The levelling bots passed "Last Resistance" because the
  server never looked at the distance: the Ship Controls stood 6 m above the dock.
  """
  use BezgelorDb.DataCase

  import ExUnit.CaptureLog

  alias BezgelorCore.{Entity, EntityId}
  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor, ReachLog}

  @character_id 4848
  # Algoroc (world 51): Woodhaven's Taxi Kiosk (Touring Woodhaven, 9087) and Bonerazer Village.
  @woodhaven {1112.52, -943.7701, -2493.77}
  @aurin_pos {1147.98, -885.7275, -1553.98}
  # Last Resistance (5594): the Ship Controls (Creature2 39962, activate range 5 m) as captured, 6 m above
  # the dock where report 7's player stood.
  @dock {-8021.9, -926.6, -1277.7}
  @controls_captured {-8022.0, -920.6, -1275.6}
  @controls 39_962

  describe "ReachLog.check/7" do
    test "a use within the unit's reach logs nothing" do
      log =
        capture_log(fn ->
          assert :ok =
                   ReachLog.check(:activate, {0.0, 0.0, 0.0}, {4.0, 0.0, 0.0}, @controls, 1, 7,
                     now: 0
                   )
        end)

      refute log =~ "[Reach]"
    end

    test "the captured Ship Controls, 6 m above the dock, are logged as out of the client's reach" do
      assert ReachLog.reach(:activate, @controls) == 5.0

      log =
        capture_log(fn ->
          assert {:far, distance, 5.0} =
                   ReachLog.check(:activate, @dock, @controls_captured, @controls, 11, 7, now: 0)

          assert distance > 5.0 + ReachLog.slack()
        end)

      assert log =~ "[Reach] character 7 used unit 11 (Creature2 39962, activate)"
      assert log =~ "not refused"
    end

    test "the same player and unit are logged at most once a minute" do
      far = fn now, unit ->
        ReachLog.check(:activate, {0.0, 0.0, 0.0}, {30.0, 0.0, 0.0}, nil, unit, 8, now: now)
      end

      log = capture_log(fn -> far.(1_000, 21) end)
      assert log =~ "[Reach]"
      refute capture_log(fn -> far.(30_000, 21) end) =~ "[Reach]"
      # Another unit is its own; the first again after a minute.
      assert capture_log(fn -> far.(30_000, 22) end) =~ "[Reach]"
      assert capture_log(fn -> far.(62_000, 21) end) =~ "[Reach]"
    end

    test "a talk or vendor interaction is measured against the service reach" do
      reach = ReachLog.reach(:interact, 34_676)
      assert reach == BezgelorWorld.Interaction.range()

      refute capture_log(fn ->
               ReachLog.check(:interact, {0.0, 0.0, 0.0}, {reach - 1.0, 0.0, 0.0}, 34_676, 31, 9,
                 now: 0
               )
             end) =~ "[Reach]"

      assert capture_log(fn ->
               ReachLog.check(:interact, {0.0, 0.0, 0.0}, {reach + 5.0, 0.0, 0.0}, 34_676, 32, 9,
                 now: 0
               )
             end) =~ "[Reach]"
    end
  end

  describe "in a zone" do
    setup do
      world_id = 51
      instance_id = 700 + rem(System.unique_integer([:positive]), 90_000)

      {:ok, _} =
        InstanceSupervisor.start_instance(world_id, instance_id, %{id: world_id, name: "Test"})

      MemoryStore.reset(@character_id)

      on_exit(fn ->
        InstanceSupervisor.stop_instance(world_id, instance_id)
        MemoryStore.reset(@character_id)
      end)

      {:ok, zone: {world_id, instance_id}}
    end

    test "a Taxi Kiosk talked to from out of reach still counts, and the use is logged", %{
      zone: zone
    } do
      # Touring Woodhaven (9087): the mailbox (index 1) is done, the tour (index 0) is optional.
      seed(9087, 1, [0, 1, 0, 0, 0, 0])
      {x, y, z} = @woodhaven
      guid = enter(zone, {x + 30.0, y, z})
      kiosk = spawn_creature(zone, 34_676, @woodhaven)

      log =
        capture_log(fn ->
          Instance.entity_interact(zone, guid, kiosk)
          assert {9087, 2, 1} = objective_update()
        end)

      assert log =~
               "[Reach] character #{@character_id} used unit #{kiosk} (Creature2 34676, interact)"
    end

    test "a Taxi Kiosk talked to from beside it counts and logs nothing", %{zone: zone} do
      seed(9087, 1, [0, 1, 0, 0, 0, 0])
      {x, y, z} = @woodhaven
      guid = enter(zone, {x + 3.0, y, z})
      kiosk = spawn_creature(zone, 34_676, @woodhaven)

      log =
        capture_log(fn ->
          Instance.entity_interact(zone, guid, kiosk)
          assert {9087, 2, 1} = objective_update()
        end)

      refute log =~ "[Reach]"
    end

    test "a unit pressed (plain and cast) from out of reach is logged, with the character id", %{
      zone: zone
    } do
      {x, y, z} = @aurin_pos
      guid = enter(zone, {x + 12.0, y, z})
      crate = spawn_creature(zone, 12_919, @aurin_pos, %{entity_type: 8})

      log =
        capture_log(fn ->
          Instance.activate_unit(zone, guid, crate, :plain)
          # (A cast message reaches the zone after the plain one; the zone is alive afterwards.)
          _ = Instance.info(zone)
        end)

      assert log =~
               "[Reach] character #{@character_id} used unit #{crate} (Creature2 12919, activate)"

      assert is_map(Instance.info(zone))
    end
  end

  # ---- helpers (as quest/audit_fixes_test.exs) --------------------------------------------------

  defp spawn_creature(zone, creature_id, position, overrides \\ %{}) do
    {:ok, guid} = Instance.spawn_creature(zone, 1, position)

    :ok =
      Instance.update_creature(zone, guid, fn c ->
        entity =
          %{c.entity | creature_id: creature_id, health: 100, position: position}
          |> Map.put(:properties, %{33 => 0.0, 101 => 0.0, 58 => 0.0, 164 => 0.0})

        c
        |> Map.put(:entity, entity)
        |> Map.put(
          :spawn_def,
          Map.merge(%{faction1: 171, faction2: 171, entity_type: 0}, overrides)
        )
      end)

    guid
  end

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

  defp enter(zone, position) do
    player = %Entity{
      guid: EntityId.player(@character_id),
      type: :player,
      name: "Tester",
      level: 7,
      position: position,
      rotation: {0.0, 0.0, 0.0},
      health: 600,
      max_health: 600
    }

    character = %{id: @character_id, class: 1, race: 1, level: 7, total_xp: 8920, faction_id: 167}
    :ok = Instance.enter(zone, player, character, fake_connection())
    EntityId.player(@character_id)
  end

  defp seed(quest_id, state, objectives),
    do:
      MemoryStore.save_quest(@character_id, %{
        id: quest_id,
        state: state,
        flags: 2,
        objectives: objectives,
        reset: nil
      })

  defp objective_update(timeout \\ 1_000) do
    assert_receive {:sent, :server_quest_objective_update, data}, timeout
    {:ok, quest_id, r} = PacketReader.read_bits(PacketReader.new(data), 15)
    {:ok, index, r} = PacketReader.read_uint32(r)
    {:ok, completed, _} = PacketReader.read_uint32(r)
    {quest_id, index, completed}
  end
end
