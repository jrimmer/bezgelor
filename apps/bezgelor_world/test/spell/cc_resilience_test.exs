defmodule BezgelorWorld.Spell.CCResilienceTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.{CCResilience, DamageCalculator}

  test "no resilience and the default modifier: the full duration" do
    assert CCResilience.duration_factor(%{level: 50, properties: %{}}) == 1.0
    assert CCResilience.scale(%{duration: 4000}, %{level: 50, properties: %{}}) == %{duration: 4000}
  end

  test "resilience shortens crowd control by GameFormula 1274's percentage, at most 40 %" do
    unit = %{level: 50, properties: %{64 => 1000.0}}
    cut = DamageCalculator.rating_value(1274, 50, 1000.0, 0.0)
    assert cut > 0 and cut <= 0.4
    assert_in_delta CCResilience.duration_factor(unit), 1.0 - cut, 1.0e-6
    assert CCResilience.scale(%{duration: 4000}, unit).duration == trunc(4000 * (1.0 - cut))

    capped = %{level: 50, properties: %{64 => 1.0e9}}
    assert_in_delta CCResilience.duration_factor(capped), 0.6, 1.0e-6
  end

  test "the CC Duration Modifier property scales it too, never below 0" do
    assert_in_delta CCResilience.duration_factor(%{level: 50, properties: %{165 => 0.5}}), 0.5, 1.0e-6
    assert CCResilience.duration_factor(%{level: 50, properties: %{165 => 0.0, 64 => 1.0e9}}) == 0.0
  end
end
