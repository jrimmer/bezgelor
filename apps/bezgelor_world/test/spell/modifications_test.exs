defmodule BezgelorWorld.Spell.ModificationsTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.Modifications

  # Pyrokinetic Flame (36821, castTime 1250, Spell4Group 586) under 78231: cast time x 1.0 - 1250.
  @flame %{id: 36_821, base_spell_id: 0, cast_time: 1250}

  test "a ModifySpell aura changes the cast time of the spells it names" do
    assert Modifications.apply_cast_time(@flame, %{auras: [78_231]}).cast_time == 0
    assert Modifications.apply_cast_time(@flame, %{auras: []}).cast_time == 1250
  end
end
