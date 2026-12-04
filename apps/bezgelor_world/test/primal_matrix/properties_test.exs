defmodule BezgelorWorld.PrimalMatrix.PropertiesTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.PrimalMatrix

  # The starting node (1) gives every class reward 65: Tenacity +30, Heroism +25, BaseHealth +25.
  test "the starting node's stat rewards" do
    assert PrimalMatrix.properties(%{1 => 1}, 1) == %{168 => 30.0, 153 => 25.0, 7 => 25.0}
    assert PrimalMatrix.properties(%{}, 1) == %{}
  end

  # Violet nodes alternate an ability point (reward 52, type 2: node 10) and an AMP point (51, type 3: node 8).
  test "ability and AMP points" do
    assert PrimalMatrix.ability_points(%{10 => 1}, 1) == 1
    assert PrimalMatrix.ability_points(%{8 => 1}, 1) == 0
    assert PrimalMatrix.amp_points(%{8 => 1}, 1) == 1
  end
end
