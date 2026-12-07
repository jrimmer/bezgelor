defmodule BezgelorWorld.Pvp.MaskTest do
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorWorld.Pvp.Mask

  @spawns [{1.0, 1.5, 2.5}, {2.0, 1.5, 2.5}, {3.0, 1.5, 2.5}, {4.0, 1.5, 2.5}]
  @rules %{to_win: 3, neutral_respawn_ms: 1_000, neutral_return_ms: 500, stolen_return_ms: 300}

  # red = 0, blue = 1
  defp started(opts \\ %{}) do
    {m, events} = @spawns |> Mask.new(Map.merge(@rules, opts)) |> Mask.start(0)
    assert [{:neutral_spawned, p}] = events
    assert p in @spawns
    m
  end

  defp ok({m, events}), do: {m, events}

  describe "start and the neutral mask" do
    test "nothing works before the match starts" do
      m = Mask.new(@spawns, @rules)
      assert {:error, :not_in_progress} = Mask.pickup_neutral(m, 1, 0, 0)
      assert {:error, :not_in_progress} = Mask.steal(m, 1, 0, 1, 0)
      assert {_m, []} = Mask.tick(m, 10_000)
    end

    test "start spawns the first neutral mask once" do
      m = started()
      assert {^m, []} = Mask.start(m, 5)
    end

    test "a player of either team picks the neutral mask up" do
      m = started()
      assert {m, [{:picked_neutral, 7, 0}]} = ok(Mask.pickup_neutral(m, 7, 0, 10))
      assert Mask.carried_by(m, 7) == {:neutral, 0}
      assert {:error, :no_neutral_mask} = Mask.pickup_neutral(m, 8, 1, 11)
    end

    test "a carrier cannot take a second mask" do
      m = started()
      {m, _} = Mask.pickup_neutral(m, 7, 0, 10)
      assert {:error, :already_carrying} = Mask.steal(m, 7, 0, 1, 11)
    end

    test "an untouched neutral mask returns to another spawn point after the timeout" do
      m = started()
      {:ground, first, _} = m.neutral
      assert {^m, []} = Mask.tick(m, 499)
      assert {_m, [{:neutral_removed}, {:neutral_spawned, p}]} = ok(Mask.tick(m, 500))
      assert p in @spawns and p != first
    end

    test "no spawn point comes back before all four were used" do
      m = started()
      {:ground, first, _} = m.neutral

      positions =
        Enum.map_reduce(1..7, m, fn i, m ->
          {m, ev} = Mask.tick(m, i * 500)
          {Enum.find_value(ev, fn {:neutral_spawned, p} -> p; _ -> nil end), m}
        end)
        |> elem(0)

      # the first four masks use the four places, then the next four again
      assert [first | Enum.take(positions, 3)] |> Enum.uniq() |> length() == 4
      assert positions |> Enum.drop(3) |> Enum.uniq() |> length() == 4
    end
  end

  describe "scoring" do
    test "socketing a neutral mask scores for the carrier's team, then the next mask comes after the delay" do
      m = started()
      {m, _} = Mask.pickup_neutral(m, 7, 1, 10)
      assert {m, [{:socketed, 7, 1, :neutral}, {:score, 1, 1}]} = ok(Mask.socket(m, 7, 1, 100))
      assert m.score == %{0 => 0, 1 => 1}
      assert Mask.carried_by(m, 7) == nil
      assert m.placed == %{7 => 1}
      assert {^m, []} = Mask.tick(m, 1_099)
      assert {_m, [{:neutral_spawned, p}]} = ok(Mask.tick(m, 1_100))
      assert p in @spawns
    end

    test "socketing without a mask is refused" do
      assert {:error, :not_carrying} = Mask.socket(started(), 7, 0, 10)
    end

    test "stealing: a thief takes the enemy mask only while it is at home" do
      m = started()
      assert {:error, :own_totem} = Mask.steal(m, 7, 0, 0, 1)
      {m, [{:stolen, 7, 0, 1}]} = Mask.steal(m, 7, 0, 1, 1)
      assert Mask.carried_by(m, 7) == {:stolen, 1, 0}
      assert {:error, :mask_not_home} = Mask.steal(m, 8, 0, 1, 2)
      assert m.stolen_count == %{7 => 1}
    end

    test "socketing a stolen mask scores and sends the owner's mask home" do
      m = started()
      {m, _} = Mask.steal(m, 7, 0, 1, 1)
      assert {m, [{:socketed, 7, 0, {:stolen, 1}}, {:score, 0, 1}]} = ok(Mask.socket(m, 7, 0, 50))
      assert m.owner_state[1] == :home
      # it can be stolen again
      assert {_m, [{:stolen, 8, 0, 1}]} = ok(Mask.steal(m, 8, 0, 1, 60))
    end

    test "first to the target wins and the game stops" do
      m = started()

      m =
        Enum.reduce(1..3, m, fn i, m ->
          # steal and place three times (stealing needs the mask home)
          {m, _} = Mask.steal(m, 7, 0, 1, i)
          {m, ev} = Mask.socket(m, 7, 0, i)
          if i == 3, do: assert({:won, 0} in ev)
          m
        end)

      assert m.winner == 0
      assert {:error, :not_in_progress} = Mask.steal(m, 8, 1, 0, 9)
      assert {^m, []} = Mask.tick(m, 100_000)
    end

    test "the leader at the time limit" do
      m = started()
      assert Mask.leader(m) == :draw
      {m, _} = Mask.steal(m, 7, 1, 0, 1)
      {m, _} = Mask.socket(m, 7, 1, 2)
      assert Mask.leader(m) == {:win, 1}
    end
  end

  describe "drops" do
    test "a dropped neutral mask lies where the carrier fell and anyone can take it" do
      m = started()
      {m, _} = Mask.pickup_neutral(m, 7, 0, 10)
      assert {m, [{:dropped, 7, :neutral, {9.0, 1.5, 9.0}}]} = ok(Mask.drop(m, 7, {9.0, 1.5, 9.0}, 20))
      assert m.neutral == {:ground, {9.0, 1.5, 9.0}, 20}
      assert {_m, [{:picked_neutral, 9, 1}]} = ok(Mask.pickup_neutral(m, 9, 1, 30))
    end

    test "dropping when nothing is carried changes nothing" do
      m = started()
      assert {^m, []} = Mask.drop(m, 7, {0.0, 1.5, 2.5}, 5)
    end

    test "a dropped neutral mask goes back to a spawn point after the timeout" do
      m = started()
      {m, _} = Mask.pickup_neutral(m, 7, 0, 10)
      {m, _} = Mask.drop(m, 7, {9.0, 1.5, 9.0}, 20)
      assert {_m, [{:neutral_removed}, {:neutral_spawned, p}]} = ok(Mask.tick(m, 520))
      assert p in @spawns
    end

    test "a dropped stolen mask: the thief's team takes it again, the owner's team sends it home" do
      m = started()
      {m, _} = Mask.steal(m, 7, 0, 1, 1)
      {m, [{:dropped, 7, {:stolen, 1}, {5.0, 1.5, 5.0}}]} = Mask.drop(m, 7, {5.0, 1.5, 5.0}, 100)
      assert m.owner_state[1] == {:dropped, {5.0, 1.5, 5.0}, 100}

      assert {m2, [{:picked_dropped, 8, 0, 1}]} = ok(Mask.pickup_dropped(m, 8, 0, 1, 110))
      assert Mask.carried_by(m2, 8) == {:stolen, 1, 0}

      assert {m3, [{:recovered, 1, :owner}]} = ok(Mask.pickup_dropped(m, 9, 1, 1, 110))
      assert m3.owner_state[1] == :home
    end

    test "a dropped stolen mask nobody takes goes home after the timeout" do
      m = started()
      {m, _} = Mask.steal(m, 7, 0, 1, 1)
      {m, _} = Mask.drop(m, 7, {5.0, 1.5, 5.0}, 100)
      assert {^m, []} = Mask.tick(m, 399)
      assert {m, [{:recovered, 1, :timeout}]} = ok(Mask.tick(m, 400))
      assert m.owner_state[1] == :home
    end

    test "no dropped mask: refused" do
      assert {:error, :no_dropped_mask} = Mask.pickup_dropped(started(), 7, 0, 1, 1)
    end
  end

  describe "the client's LuaEvents (MatchTracker.lua)" do
    test "each event maps to the arguments the tracker reads" do
      # neutral spawned -> FlagSpawned
      assert Mask.lua_events({:neutral_spawned, {0.0, 1.5, 2.5}}) == [{54, 0}]
      # a Blue / Red player collects the neutral mask: arg 1 Blue, 0 Red
      assert Mask.lua_events({:picked_neutral, 1, 1}) == [{55, 1}]
      assert Mask.lua_events({:picked_neutral, 1, 0}) == [{55, 0}]
      # a thief: arg 1 Blue, 2 Red
      assert Mask.lua_events({:stolen, 1, 1, 0}) == [{58, 1}]
      assert Mask.lua_events({:stolen, 1, 0, 1}) == [{58, 2}]
      assert Mask.lua_events({:picked_dropped, 1, 1, 0}) == [{60, 1}]
      assert Mask.lua_events({:picked_dropped, 1, 0, 1}) == [{60, 2}]
      assert Mask.lua_events({:socketed, 1, 1, :neutral}) == [{56, 1}]
      assert Mask.lua_events({:socketed, 1, 0, {:stolen, 1}}) == [{56, 2}]
      # recovered: arg 1 when a Red thief's mask went home (owner Blue), 2 for a Blue thief's
      assert Mask.lua_events({:recovered, 1, :timeout}) == [{59, 1}]
      assert Mask.lua_events({:recovered, 0, :owner}) == [{59, 2}]
    end

    test "drops: 3 Blue / 4 Red for the neutral mask, 1 a Red thief / 2 a Blue thief for a stolen one" do
      assert Mask.lua_drop({:neutral, 1}) == [{57, 3}]
      assert Mask.lua_drop({:neutral, 0}) == [{57, 4}]
      assert Mask.lua_drop({:stolen, 1, 0}) == [{57, 1}]
      assert Mask.lua_drop({:stolen, 0, 1}) == [{57, 2}]
    end
  end
end
