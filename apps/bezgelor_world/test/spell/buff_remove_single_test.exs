defmodule BezgelorWorld.Spell.BuffRemoveSingleTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.AuraPackets

  test "an expired buff of one stack takes the single remove; stacked or dispelled takes the full one" do
    aura = %{cast_id: 7, stacks: 1}
    single = AuraPackets.buff_remove(42, aura, :expired)

    assert single != AuraPackets.buff_remove(42, aura, :dispelled)
    assert AuraPackets.buff_remove(42, %{aura | stacks: 3}, :expired) == AuraPackets.buff_remove(42, aura, :dispelled)
  end
end
