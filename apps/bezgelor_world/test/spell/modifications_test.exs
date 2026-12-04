defmodule BezgelorWorld.Spell.ModificationsTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.Modifications

  # Pyrokinetic Flame (36821, castTime 1250, Spell4Group 586) under 78231: cast time x 1.0 - 1250.
  @flame %{id: 36_821, base_spell_id: 0, cast_time: 1250}

  test "a ModifySpell aura changes the cast time of the spells it names" do
    assert Modifications.apply_cast_time(@flame, %{auras: [78_231]}).cast_time == 0
    assert Modifications.apply_cast_time(@flame, %{auras: []}).cast_time == 1250
  end

  # "Nano Field - T4 Free Cost" (73025) takes 20 off the cost of Nano Field (Spell4Base 23531).
  test "a ModifySpell aura changes the cost of the spells of its base" do
    nano = %{id: 0, base_spell_id: 23_531}
    assert Modifications.cost(20, 0, nano, %{auras: [73_025]}) == 0
    assert Modifications.cost(20, 0, nano, %{auras: []}) == 20
  end

  # "Nano Field - T4 Free Cost" changes the first cost only (parameter 8); the second (9) stays.
  test "a cost change reaches its own cost slot" do
    nano = %{id: 0, base_spell_id: 23_531}
    assert Modifications.cost(20, 1, nano, %{auras: [73_025]}) == 20
  end
end
