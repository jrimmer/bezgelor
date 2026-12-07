defmodule BezgelorWorld.Pvp.WarplotTest do
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorWorld.Pvp.Warplot

  @rules %{energy: 100, upkeep_per_s: 1, death: 10, plug_destroyed: 20, generator_destroyed: 30, capture_s: 3, node_paks: 2}

  defp new, do: Warplot.new([:a, :b], @rules)

  test "deaths, plugs and upkeep drain the team's Energy" do
    {m, [{:energy, 0, 90}]} = Warplot.death(new(), 0)
    {m, [{:energy, 1, 80}]} = Warplot.plug_destroyed(m, 1)
    {m, events} = Warplot.tick(m, %{})
    assert {:energy, 0, 89} in events and {:energy, 1, 79} in events
    assert m.winner == nil
  end

  test "a team at 0 Energy loses" do
    m = Warplot.new([], %{@rules | energy: 15})
    {m, _} = Warplot.death(m, 1)
    {m, events} = Warplot.death(m, 1)
    assert {:won, 0, :energy} in events
    assert m.winner == 0
    # nothing changes after the end
    assert {^m, []} = Warplot.death(m, 0)
  end

  test "both generators down loses; one is not enough" do
    {m, events} = Warplot.generator_destroyed(new(), 1, :north)
    assert {:generator_destroyed, 1, :north} in events
    assert m.winner == nil
    # the same generator twice changes nothing
    assert {^m, []} = Warplot.generator_destroyed(m, 1, :north)
    {m, events} = Warplot.generator_destroyed(m, 1, :south)
    assert {:won, 0, :generators} in events
    assert m.winner == 0
  end

  test "an uncontested node is captured after capture_s seconds and pays its owner" do
    here = %{a: %{0 => 2}}
    {m, _} = Warplot.tick(new(), here)
    {m, _} = Warplot.tick(m, here)
    {m, events} = Warplot.tick(m, here)
    assert {:node_captured, :a, 0} in events
    {m, events} = Warplot.tick(m, %{})
    assert {:paks, 0, 4} in events
    assert {:ok, m} = Warplot.spend(m, 0, 3)
    assert {:error, :not_enough} = Warplot.spend(m, 0, 3)
  end

  test "a contested node is not captured" do
    contested = %{a: %{0 => 1, 1 => 1}}
    m = Enum.reduce(1..5, new(), fn _, m -> elem(Warplot.tick(m, contested), 0) end)
    assert m.nodes[:a].owner == nil
  end

  test "a base opens when its enemy holds a node on each side and the centre" do
    sides = %{r: 0, c: :center, b: 1}
    m = Warplot.new([:r, :c, :b], @rules)
    own = fn m, id, team -> put_in(m.nodes[id].owner, team) end
    refute Warplot.base_open?(m, 0, sides)
    m = m |> own.(:b, 1) |> own.(:c, 1)
    refute Warplot.base_open?(m, 0, sides)
    m = own.(m, :r, 1)
    assert Warplot.base_open?(m, 0, sides)
    refute Warplot.base_open?(m, 1, sides)
  end

  test "at the time limit the team with more Energy wins" do
    {m, _} = Warplot.death(new(), 0)
    assert {%{winner: 1}, [{:won, 1, :time}]} = Warplot.time_up(m)
    assert {%{winner: :draw}, _} = Warplot.time_up(new())
  end
end
