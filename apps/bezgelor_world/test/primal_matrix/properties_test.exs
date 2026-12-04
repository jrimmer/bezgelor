defmodule BezgelorWorld.PrimalMatrix.PropertiesTest do
  use ExUnit.Case, async: true

  alias BezgelorWorld.PrimalMatrix

  # The starting node (1) gives every class reward 65: Tenacity +30, Heroism +25, BaseHealth +25.
  test "the starting node's stat rewards" do
    assert PrimalMatrix.properties(%{1 => 1}, 1) == %{168 => 30.0, 153 => 25.0, 7 => 25.0}
    assert PrimalMatrix.properties(%{}, 1) == %{}
  end
end
