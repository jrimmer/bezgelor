defmodule BezgelorWorld.Quest.RowsdowerAtStakeTest do
  @moduledoc """
  Rowsdower at Stake (Quest2 7000, Celestion, level 9): nobody had finished it. Every character
  that holds it in production is an Exile (Faction2 167), and its first step, "Round up some
  Rowsdowers" (QuestObjective 12751, ActivateTargetGroup on TargetGroup 4015, count 3), had no
  way to be done by one: the group's Rowsdower 32882 and the scan rowsdowers 33411 and 45892
  have no activate spell, and the quest's own Rowsdower 33385 (spawned since the usable-member
  fix) is pressable only under its prerequisiteIdAnimState 18, BaseFaction 166 Dominion.

  The quest's ability is Spell4 36312 "Q7000 - Rowsdower Roundup" ("Round up a rowsdower.", a
  2 s cast, 15 m): its Spell4Base's cast group is TargetGroup 4015 itself, and no table grants
  it. It is the objective's ability on the quest tracker (`tools/quest_zone_abilities.py`, third
  rule); its Activate effect uses the Rowsdower it is cast at. These tests play the quest as an
  Exile, from a log stuck at 0/3 as the production characters are.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Quest.{Abilities, MemoryStore, QuestLog, ZoneAbilities}

  @quest 7000
  @round_up 12_751
  @roundup 36_312
  @rowsdower 32_882
  @hitching_post 33_075
  @exile 167
  # Rowsdowers 32882 in Tanglewood Grove (creature_spawns.json, world 51), by the map marker
  # 50240 of the round-up step: A and B are 6.8 m apart, C is 34 m from A.
  @rowsdower_a {2273.4, -900.4, -1661.5}
  @rowsdower_b {2272.0, -901.5, -1668.1}
  @rowsdower_c {2262.5, -906.8, -1693.5}
  # The Hitching Post 33075, at the marker 25408 of the last two steps.
  @post_at {2215.8, -878.2, -1486.9}
  # CastResult SpellPreRequisites.
  @prerequisites 0x11

  defp objectives(id),
    do: (id |> MemoryStore.dump() |> get_in([:quests, @quest]) || %{})[:objectives]

  test "Rowsdower Roundup is the round-up step's ability while it is open" do
    assert ZoneAbilities.spell_for(@round_up) == @roundup
    assert ZoneAbilities.objectives_of(@roundup) == [@round_up]
    assert ZoneAbilities.radius(@roundup) == 15.0

    stuck = QuestLog.new([%{id: @quest, state: 1, flags: 2, objectives: [0, 0, 0], reset: nil}])
    assert {@roundup, @round_up} in Abilities.wanted(stuck)

    # At world entry: "Use quest ability" on objective 12751 (reason 2).
    assert [{:server_quest_spell_shortcut, data}] = Abilities.entry_packets(stuck)
    {:ok, @roundup, r} = PacketReader.read_bits(PacketReader.new(data), 18)
    {:ok, 2, r} = PacketReader.read_bits(r, 3)
    {:ok, @round_up, _} = PacketReader.read_uint32(r)

    rounded_up =
      QuestLog.new([%{id: @quest, state: 1, flags: 2, objectives: [3, 0, 0], reset: nil}])

    refute Abilities.allowed?(rounded_up, @roundup)
  end

  describe "an Exile holding the quest at 0/3 in Tanglewood Grove" do
    setup do
      id = 74_000 + System.unique_integer([:positive])
      MemoryStore.reset(id)
      on_exit(fn -> MemoryStore.reset(id) end)

      MemoryStore.save_quest(id, %{
        id: @quest,
        state: 1,
        flags: 2,
        objectives: [0, 0, 0],
        reset: nil
      })

      zone = start_zone(world_id: 51, instance_id: 840_000 + System.unique_integer([:positive]))
      {:ok, id: id, zone: zone}
    end

    test "rounds up three Rowsdowers, secures them to the post and kills the monster", %{
      id: id,
      zone: zone
    } do
      {x, y, z} = @rowsdower_b

      guid =
        enter(zone, connection(),
          id: id,
          position: {x - 3.0, y, z},
          character: [level: 9, faction_id: @exile, race: 1]
        )

      collect_packets(200)

      # Each cast at a Rowsdower (the client sends the targeted unit) rounds it up: one count.
      for {at, count} <- [{@rowsdower_b, 1}, {@rowsdower_a, 2}, {@rowsdower_c, 3}] do
        {ux, uy, uz} = at
        Instance.player_moved(zone, guid, {ux - 3.0, uy, uz}, nil)
        cast_roundup(zone, guid, rowsdower(zone, at))
        assert objectives(id) == [count, 0, 0]
      end

      # Done: the ability leaves the tracker.
      log = QuestLog.new([MemoryStore.dump(id) |> get_in([:quests, @quest])])
      refute Abilities.allowed?(log, @roundup)

      # Secure the Rowsdowers to the post (ActivateEntity 12764: the Hitching Post's 1 s
      # activation), then the monster's step (12763, CompleteEvent 316, an event the client
      # data lacks: being at the marker stands in for it).
      {px, py, pz} = @post_at
      Instance.player_moved(zone, guid, {px + 2.0, py, pz}, nil)
      [post] = creatures_of(zone, @hitching_post, @post_at, 1.0)
      Instance.activate_unit(zone, guid, post.entity.guid, :cast, 21)
      assert eventually(fn -> Enum.at(objectives(id), 1) == 1 end, 3_000)

      Instance.player_moved(zone, guid, {px + 1.0, py, pz}, nil)
      assert eventually(fn -> objectives(id) == [3, 1, 1] end, 3_000)
    end

    # Retest r12 N6 (vm1, 2026-12-03): `/c why` on a Rowsdower told the Exile "Its people are at
    # peace with you, so you cannot attack it". That rule is about hurting it; the round-up is no
    # attack. Every kind of Rowsdower the step names (TargetGroup 4015) near its markers: the
    # quest's own 33385 (at marker 50240, where `/c teleport location 50240` lands) and the scan
    # rowsdowers 33411 and 45892 (Rowsdower Friendly), each at peace with the Exile and each
    # rounded up by one cast. 32882 is the first test's.
    test "the Exile rounds up every kind of Rowsdower, though each is at peace with them", %{
      id: id,
      zone: zone
    } do
      kinds = [
        {33_385, {2267.19, -899.613, -1651.44}},
        {33_411, {2310.152, -902.6175, -1661.638}},
        {45_892, {2286.98, -906.3612, -1757.3}}
      ]

      {x, y, z} = @post_at

      guid =
        enter(zone, connection(),
          id: id,
          position: {x, y, z - 100.0},
          character: [level: 9, faction_id: @exile, race: 1]
        )

      collect_packets(200)

      for {{creature_id, at}, count} <- Enum.with_index(kinds, 1) do
        {ux, uy, uz} = at
        unit = unit_of(zone, creature_id, at)
        spell_unit = BezgelorWorld.Spell.Unit.from_creature(unit)

        assert BezgelorWorld.Faction.at_peace?(@exile, %{}, %{
                 faction: spell_unit.faction,
                 creature_id: creature_id
               }),
               "creature #{creature_id} (faction #{spell_unit.faction}) is at peace with an Exile"

        refute BezgelorWorld.Faction.units_hostile?(
                 %{type: :player, faction: @exile, reputation: %{}},
                 spell_unit
               )

        Instance.player_moved(zone, guid, {ux - 3.0, uy, uz}, nil)
        cast_roundup(zone, guid, unit.entity.guid)
        assert objectives(id) == [count, 0, 0], "a cast at creature #{creature_id} counts"
      end
    end

    test "a press with no Rowsdower within 15 m is refused and counts nothing", %{
      id: id,
      zone: zone
    } do
      {x, y, z} = @rowsdower_a

      guid =
        enter(zone, connection(),
          id: id,
          position: {x + 200.0, y, z},
          character: [level: 9, faction_id: @exile, race: 1]
        )

      collect_packets(200)
      press(zone, guid, 0, 7)
      assert {7, @roundup, @prerequisites} in cast_results(collect_packets(300))
      assert objectives(id) == [0, 0, 0]
    end

    test "one cast counts one Rowsdower, the one it was cast at, even with another nearer, and once",
         %{
           id: id,
           zone: zone
         } do
      # Stand by A (B is 6.8 m away) and cast at B.
      {x, y, z} = @rowsdower_a

      guid =
        enter(zone, connection(),
          id: id,
          position: {x + 1.0, y, z},
          character: [level: 9, faction_id: @exile, race: 1]
        )

      collect_packets(200)
      a = rowsdower(zone, @rowsdower_a)
      b = rowsdower(zone, @rowsdower_b)
      cast_roundup(zone, guid, b)
      assert objectives(id) == [1, 0, 0]

      # B is rounded up: a press at it is refused ("That rowsdower has already been rounded up!",
      # target prerequisite 12467) and no other Rowsdower is used for it; A, the nearer one,
      # still counts.
      collect_packets(100)
      press(zone, guid, b, 8)
      assert {8, @roundup, @prerequisites} in cast_results(collect_packets(300))
      Process.sleep(2_300)
      assert objectives(id) == [1, 0, 0]
      cast_roundup(zone, guid, a)
      assert objectives(id) == [2, 0, 0]
    end
  end

  defp rowsdower(zone, at) do
    [unit | _] =
      zone
      |> creatures_of(@rowsdower, at, 2.0)
      |> Enum.sort_by(&distance(&1.entity.position, at))

    unit.entity.guid
  end

  defp unit_of(zone, creature_id, at) do
    [unit | _] =
      zone
      |> creatures_of(creature_id, at, 2.0)
      |> Enum.sort_by(&distance(&1.entity.position, at))

    unit
  end

  defp distance({ax, ay, az}, {bx, by, bz}),
    do: :math.sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by) + (az - bz) * (az - bz))

  defp press(zone, guid, target, client_cast_id) do
    Instance.cast_objective_ability(zone, guid, %{
      spell4_id: @roundup,
      target_id: target,
      client_cast_id: client_cast_id
    })

    _ = Instance.info(zone)
  end

  # A press at `unit` and its 2 s cast.
  defp cast_roundup(zone, guid, unit) do
    press(zone, guid, unit, 7)
    Process.sleep(2_600)
    _ = Instance.info(zone)
  end

  defp cast_results(packets) do
    for {:server_spell_cast_result, data} <- packets do
      {:ok, cast_id, r} = PacketReader.read_uint32(PacketReader.new(data))
      {:ok, spell4_id, r} = PacketReader.read_bits(r, 18)
      {:ok, result, _} = PacketReader.read_bits(r, 9)
      {cast_id, spell4_id, result}
    end
  end
end
