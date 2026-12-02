defmodule BezgelorWorld.Spell.PropertyModifierBudgetTest do
  @moduledoc """
  UnitPropertyModifier effects whose amount is an ItemBudget parameter (type 18): the level
  budget x the property's valuePerPoint x the parameter's value, the amount the client's tooltip
  shows. Smoked Cubacon's (item 18489) buff 34816 holds its whole amount there (effects 69347,
  property 34 Rating_CritChanceIncrease, valuePerPoint 10, and 69348, property 7 BaseHealth,
  valuePerPoint 18, both x1.0); Omic's Roan Stew's (item 4730) buff effect 6403 is a flat +180.
  Only the food buffs (Spell.FoodBuffs) get the amount for now; the other type 18 modifiers stay
  as they were.
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.Spell.PropertyModifiers

  defp effect(id) do
    {:ok, effect} = Store.get(:spell4_effects, id)
    effect
  end

  defp aura(effect), do: %{modifier: PropertyModifiers.from_effect(effect)}

  defp eat(effect_ids, level, properties) do
    auras = Enum.map(effect_ids, &aura(effect(&1)))
    PropertyModifiers.apply(properties, auras, level, &Store.unit_property_default/1)
  end

  test "Smoked Cubacon raises Critical Hit rating and Health by the level budget" do
    # Level 3: budget 5 + 0.3 x 3 = 5.9; 59 rating and 106 health (106.2, rounded).
    assert %{34 => 59.0, 7 => 1306.0} = eat([69347, 69348], 3, %{34 => 0.0, 7 => 1200.0})
    # Level 50: budget 20; 200 rating and 360 health.
    assert %{34 => 200.0, 7 => 360.0} = eat([69347, 69348], 50, %{34 => 0.0, 7 => 0.0})
  end

  test "Omic's Roan Stew stays a flat +180 Max Health at any level" do
    assert %{7 => 1380.0} = eat([6403], 3, %{7 => 1200.0})
    assert %{7 => 1380.0} = eat([6403], 50, %{7 => 1200.0})
  end

  test "a type 18 modifier of a spell that is not a food buff stays as it was" do
    # Effect 61177 (Spell4 32466): an ItemBudget parameter, not a food buff.
    e = effect(61177)
    assert e.parameterType00 == 18 and e.parameterValue00 != 0
    refute BezgelorWorld.Spell.FoodBuffs.buff_spell?(e.spellId)

    without = Map.drop(e, [:parameterType00, :parameterValue00])
    property = e.dataBits00

    for level <- [3, 50] do
      assert PropertyModifiers.apply(%{property => 100.0}, [aura(e)], level) ==
               PropertyModifiers.apply(%{property => 100.0}, [aura(without)], level)
    end
  end

  test "parameters of other types still leave the modifier as it was" do
    base = effect(69347)

    for type <- [1, 10, 12, 13] do
      e = Map.merge(base, %{parameterType00: type, parameterValue00: 1.0})
      assert PropertyModifiers.apply(%{34 => 5.0}, [aura(e)], 50) == %{34 => 5.0}
    end

    e = Map.merge(base, %{parameterValue00: 0.0})
    assert PropertyModifiers.apply(%{34 => 5.0}, [aura(e)], 50) == %{34 => 5.0}
  end
end