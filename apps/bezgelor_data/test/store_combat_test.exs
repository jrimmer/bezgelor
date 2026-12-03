defmodule BezgelorData.StoreCombatTest do
  use ExUnit.Case

  alias BezgelorData.Store

  describe "damage formula data" do
    test "GameFormula entries carry the client's armor and power constants" do
      # 1234: armor mitigation (cap 75%), 1266: assault/support power scaling.
      assert {:ok, %{dataint01: 75, datafloat0: 50.0, datafloat01: 0.008}} =
               Store.get_game_formula(1234)

      assert {:ok, %{datafloat0: 0.25, datafloat01: 0.25}} = Store.get_game_formula(1266)
    end

    test "UnitProperty2 defaults" do
      assert Store.unit_property_default(0) == 1.0
      # DamageDealtMultiplierPhysical
      assert Store.unit_property_default(141) == 1.0
      # AssaultRating
      assert Store.unit_property_default(35) == 0.0
      # CriticalHitSeverityMultiplier
      assert Store.unit_property_default(127) == 1.5
      assert Store.unit_property_default(9_999) == 0.0
    end
  end

  describe "factions" do
    test "faction tree and relationships" do
      assert {:ok, %{id: 166}} = Store.get_faction2(166)
      assert Enum.all?(Store.get_faction2_children(165), &(&1.faction2IdParent == 165))

      assert [%{factionId0: 166} | _] = Store.get_faction2_relationships(166)
      assert Store.get_faction2_relationships(0) == []
    end
  end

  describe "positional cones (prerequisite type 108)" do
    # An extraction made before PositionalRequirement was listed lacks it; the server only logs
    # that at start (BezgelorData.DataDir.missing_required/0), so fail here.
    test "PositionalRequirement is extracted: 52 rows, 53 is behind (180, 140)" do
      assert BezgelorData.DataDir.missing_required() == []
      assert Store.count(:positional_requirements) == 52

      assert %{angleCenter: 180, angleRange: 140, flags: 0} =
               Store.positional_requirement(53)

      assert Store.positional_requirement(999_999) == nil
    end
  end

  test "model hit radius" do
    assert Store.get_model_hit_radius(3) == 1.4
    assert Store.get_model_hit_radius(999_999) == nil
  end
  test "spell thresholds (multi-tap follow-ups) by parent, in order" do
    assert [32079, 32080] = Enum.map(Store.get_spell4_thresholds(32078), & &1.spell4IdToCast)
    assert [66987, 71125, 71126] = Enum.map(Store.get_spell4_thresholds(58524), & &1.spell4IdToCast)
    assert Store.get_spell4_thresholds(58591) == []
  end
end
