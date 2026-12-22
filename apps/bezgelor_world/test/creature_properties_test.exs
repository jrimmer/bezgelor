defmodule BezgelorWorld.CreaturePropertiesTest do
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.CreatureProperties

  # Creature2 30515 (a Northern Wilds hostile): archetype, difficulty and tier rows.
  @creature 30515

  defp multiplier(table, id, property) do
    {:ok, %{multipliers: m}} = Store.get(table, id)
    Enum.at(m, property)
  end

  defp default(creature, level, property) do
    {:ok, c} = Store.get(:creatures, creature)
    {:ok, %{values: row}} = Store.get(:creature_levels, level)

    Enum.at(row, property) * multiplier(:creature_archetypes, c.archetype_id, property) *
      multiplier(:creature_difficulties, c.difficulty_id, property) *
      multiplier(:creature_tiers, c.tier_id, property)
  end

  test "level properties x archetype x difficulty x tier" do
    for p <- [0, 35, 40, 42] do
      assert_in_delta CreatureProperties.property(@creature, 4, p), default(@creature, 4, p), 1.0e-6
    end
  end

  test "max health is BaseHealth plus 14 x Stamina" do
    expected = default(@creature, 4, 7) + 14 * default(@creature, 4, 40)

    assert_in_delta CreatureProperties.property(@creature, 4, 7), expected, 1.0e-6
    assert CreatureProperties.max_health(@creature, 4) == trunc(expected)
  end

  # The Health stat the retail servers sent (NexusForever world database captures,
  # final live era) and archived Jabbithole pages: docs/design/semantic-registry.md.
  test "max health equals the retail captures" do
    # Creature 30515 captured at level 21 and 22 (12 spawns each)
    assert CreatureProperties.max_health(@creature, 21) == 6705
    assert CreatureProperties.max_health(@creature, 22) == 7220
  end

  test "a BaseHealth override replaces the default, without multipliers" do
    # 58835 (difficulty 3, archetype 25) has BaseHealth 1200 in
    # Creature2OverrideProperties; captured at level 38 with 3937 health.
    assert CreatureProperties.max_health(58_835, 38) == 3937
    stamina = default(58_835, 38, 40)
    assert_in_delta CreatureProperties.property(58_835, 38, 7), 1200 + 14 * stamina, 1.0e-6
  end

  test "Stormtalon's Lair bosses match the archived normal-mode health" do
    # Jabbithole (Drop 5): Stormtalon 225,000, Blade-Wind 117,590, Aethros 137,250 at level 20
    assert CreatureProperties.max_health(17_163, 20) == 225_000
    assert CreatureProperties.max_health(17_160, 20) == 117_590
    assert CreatureProperties.max_health(17_166, 20) == 137_250
  end

  test "an XpMultiplier override replaces the default, at any level" do
    # Dominion Ultrabot (a Superior, 1.75): 0.4 of its own.
    for level <- [1, 6, 50] do
      assert_in_delta CreatureProperties.property(12_526, level, 131), 0.4, 1.0e-6
      assert_in_delta CreatureProperties.properties(12_526, level)[131], 0.4, 1.0e-6
    end

    # Pinewrath Branchsnapper, a Superior without one.
    assert CreatureProperties.property(61_576, 11, 131) == 1.75
  end

  test "overrides of other properties are not applied yet" do
    # Stormtalon's interrupt armor override (-1) waits for #240
    assert_in_delta CreatureProperties.property(17_163, 20, 44), default(17_163, 20, 44), 1.0e-6
  end

  test "properties from 100 up use the last CreatureLevel row" do
    last = length(Store.list(:creature_levels))
    {:ok, %{values: row}} = Store.get(:creature_levels, last)
    {:ok, c} = Store.get(:creatures, @creature)

    expected =
      Enum.at(row, 1) * multiplier(:creature_archetypes, c.archetype_id, 101) *
        multiplier(:creature_difficulties, c.difficulty_id, 101) *
        multiplier(:creature_tiers, c.tier_id, 101)

    assert_in_delta CreatureProperties.property(@creature, 4, 101), expected, 1.0e-6
  end

  test "properties/2 agrees with property/3" do
    all = CreatureProperties.properties(@creature, 4)
    assert map_size(all) == 200

    for p <- [0, 7, 35, 40, 42, 101, 141, 175] do
      assert_in_delta all[p], CreatureProperties.property(@creature, 4, p), 1.0e-9
    end

    for p <- [7, 40, 44] do
      assert_in_delta CreatureProperties.properties(58_835, 38)[p], CreatureProperties.property(58_835, 38, p), 1.0e-9
    end
  end

  test "health grows with level" do
    assert CreatureProperties.max_health(@creature, 10) >
             CreatureProperties.max_health(@creature, 4)
  end
end
