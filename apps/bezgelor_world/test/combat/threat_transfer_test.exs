defmodule BezgelorWorld.Zone.ThreatTransferTest do
  @moduledoc "ThreatTransfer (Engineer Code Red): how a holder's threat divides, for damage and for healing."
  use ExUnit.Case, async: true

  alias BezgelorWorld.Zone.HealThreat

  test "each caster takes its share and the holder keeps the rest" do
    assert {kept, [{2, 25}]} = HealThreat.split([{2, 0.25}], 1, 100)
    assert_in_delta kept, 75.0, 0.001
  end

  test "shares over 100% are scaled down together" do
    assert {kept, [{2, 50}, {3, 50}]} = HealThreat.split([{2, 0.75}, {3, 0.75}], 1, 100)
    assert_in_delta kept, 0.0, 0.001
  end

  test "a holder's own transfer and an empty list change nothing" do
    assert {kept, []} = HealThreat.split([{1, 0.5}], 1, 100)
    assert_in_delta kept, 100.0, 0.001
    assert {_, []} = HealThreat.split([], 1, 100)
  end
end
