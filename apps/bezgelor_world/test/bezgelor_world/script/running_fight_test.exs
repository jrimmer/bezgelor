defmodule BezgelorWorld.Script.RunningFightTest.FreebotFight do
  @moduledoc false
  use BezgelorWorld.Script

  alias BezgelorWorld.Script.RunningFight

  # The Gas 'n' Guzzle's units on a short, quick trail of a test zone.
  def fight do
    %{
      name: "Test",
      world_id: 1,
      creature_id: 21_650,
      levels: [22, 23],
      display_info: 21_328,
      guard_id: 21_649,
      pairs: 2,
      pair_gap_ms: 100,
      speed: 10.0,
      reach: 7.0,
      strike_ms: 400,
      fells: 2,
      rest_ms: 60_000,
      stay_ms: 20_000,
      watch_range: 100.0,
      streams: [
        %{
          name: "a",
          first_ms: 600_000,
          guard: {0.0, 0.0, 0.0},
          trail: [{30.0, 0.0, 0.0}, {15.0, 0.0, 0.0}]
        }
      ]
    }
  end

  @impl true
  def on_load(ctx) do
    {timers, state} = RunningFight.on_load([fight()], ctx)
    {[{:spawn, 21_649, {0.0, 0.0, 0.0}, %{tag: :guard, level: 60}} | timers], state}
  end

  @impl true
  def on_timer(name, data, ctx), do: RunningFight.on_timer(name, data, ctx)

  @impl true
  def on_signal(:freebot, at, _ctx),
    do: [
      {:spawn, 21_650, at, %{tag: :lone, level: 22}},
      {:set_flags, {:spawned, :lone}, %{hit_credit: true}}
    ]

  # The same unit without the mark: an ordinary creature.
  def on_signal(:ordinary, at, _ctx), do: [{:spawn, 21_650, at, %{tag: :lone, level: 22}}]
  def on_signal(:kill_freebot, _data, _ctx), do: [{:kill, {:spawned, :lone}}]
  def on_signal(_name, _data, _ctx), do: :ok
end

defmodule BezgelorWorld.Script.RunningFightTest do
  @moduledoc """
  A running fight (`Script.RunningFight`, report 2743): groups run to their guard and fall there, only
  with a player near, never more than the limit, and a player who only watches gains nothing.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.DesignedSpawns
  alias BezgelorWorld.Script.RunningFight
  alias BezgelorWorld.Script.RunningFightTest.FreebotFight

  @freebot 21_650
  @guard 21_649
  @check {:check, {"Test", "a"}}
  @name "FreebotFight"

  defp zone, do: start_zone(scripts: [{:map, :all, FreebotFight, nil}])
  defp look(zone), do: trigger(zone, @name, :on_timer, [@check, nil])
  defp freebots(zone), do: creatures_of(zone, @freebot, {0.0, 0.0, 0.0})
  defp living(zone), do: Enum.count(freebots(zone), &(&1.ai.state != :dead))

  defp watcher(zone, position),
    do: enter(zone, connection(), position: position, health: 1_000_000, character: [level: 22])

  describe "the fight in a zone" do
    test "nobody near: no group sets off" do
      zone = zone()
      look(zone)
      watcher(zone, {500.0, 0.0, 500.0})
      look(zone)

      assert script_state(zone, @name).out == %{}
      assert freebots(zone) == []
    end

    test "with a player near a group runs to the guard and falls there, and the watcher gains nothing" do
      zone = zone()
      watcher(zone, {0.0, 0.0, 70.0})
      look(zone)
      # A second look while the group sets off sends no second group.
      look(zone)

      assert eventually(
               fn -> length(freebots(zone)) == RunningFight.limit(FreebotFight.fight()) end,
               5_000
             )

      over =
        eventually(
          fn ->
            assert living(zone) <= RunningFight.limit(FreebotFight.fight())
            script_state(zone, @name).out == %{}
          end,
          15_000
        )

      assert over
      assert Enum.all?(freebots(zone), &(&1.ai.state == :dead))
      # At the guard, not on the trail.
      assert Enum.all?(freebots(zone), &near_guard?(&1.entity.position))
      refute_packet(:server_experience_gained, 500)

      # The guard took no harm and is in no fight.
      [guard] = creatures_of(zone, @guard, {0.0, 0.0, 0.0})
      assert guard.entity.health == guard.entity.max_health
      assert guard.ai.state != :combat

      # The next group waits for its rest.
      look(zone)
      assert script_state(zone, @name).out == %{}
      assert script_errors(zone) == []
    end

    defp near_guard?({x, _, z}), do: :math.sqrt(x * x + z * z) <= FreebotFight.fight().reach
  end

  describe "a freebot that dies by the guard's hand" do
    # It notices a player beside it and fights; a script's kill ends it.
    test "gives nothing to a player it fought who never damaged it" do
      zone = zone()
      player = watcher(zone, {60.0, 0.0, 60.0})
      trigger(zone, @name, :on_signal, [:freebot, {62.0, 0.0, 60.0}])

      assert eventually(
               fn -> match?([%{ai: %{state: :combat, target_guid: ^player}}], freebots(zone)) end,
               5_000
             )

      trigger(zone, @name, :on_signal, [:kill_freebot, nil])
      assert [%{ai: %{state: :dead}}] = freebots(zone)
      refute_packet(:server_experience_gained, 500)
    end

    test "gives its experience to a player who damaged it" do
      zone = zone()
      player = watcher(zone, {60.0, 0.0, 60.0})
      trigger(zone, @name, :on_signal, [:freebot, {62.0, 0.0, 60.0}])
      [freebot] = freebots(zone)
      {:ok, :damaged, _} = damage(zone, freebot.entity.guid, player, 10)

      trigger(zone, @name, :on_signal, [:kill_freebot, nil])
      await_packet(:server_experience_gained)
    end
  end

  describe "an ordinary creature that a script kills" do
    test "still pays everyone on its threat list, the one it only noticed too" do
      zone = zone()
      noticed = watcher(zone, {60.0, 0.0, 60.0})
      trigger(zone, @name, :on_signal, [:ordinary, {62.0, 0.0, 60.0}])

      assert eventually(
               fn ->
                 match?([%{ai: %{state: :combat, target_guid: ^noticed}}], freebots(zone))
               end,
               5_000
             )

      # (far off: on the list for its hit alone)
      hitter =
        enter(zone, connection(),
          id: 7_302,
          position: {75.0, 0.0, 75.0},
          health: 1_000_000,
          character: [level: 22]
        )

      [freebot] = freebots(zone)
      {:ok, :damaged, _} = damage(zone, freebot.entity.guid, hitter, 10)
      assert {xp(zone, noticed), xp(zone, hitter)} == {0, 0}

      trigger(zone, @name, :on_signal, [:kill_freebot, nil])
      assert [%{ai: %{state: :dead}}] = freebots(zone)
      assert xp(zone, noticed) > 0
      assert xp(zone, hitter) > 0
    end

    defp xp(zone, guid) do
      pid = BezgelorWorld.ProcessLookup.whereis(BezgelorWorld.ZoneRegistry, zone)
      get_in(:sys.get_state(pid).player_info, [guid, :character, :total_xp]) || 0
    end
  end

  describe "the Gas 'n' Guzzle's record" do
    setup do
      [fight] = RunningFight.fights(51)
      %{fight: fight}
    end

    test "is the capture's 28 places, on two trails", %{fight: fight} do
      assert RunningFight.limit(fight) == 28
      assert Enum.map(fight.streams, & &1.name) == ["west", "east"]
      assert RunningFight.fights(22) == []
    end

    test "every attacker's way ends in its guard's reach", %{fight: fight} do
      for stream <- fight.streams, i <- 0..(2 * fight.pairs - 1) do
        {gx, _, gz} = stream.guard
        {x, _, z} = stream |> RunningFight.route(i) |> List.last()
        assert :math.sqrt((x - gx) ** 2 + (z - gz) ** 2) < fight.reach
      end
    end

    test "its guards are the captured ones, and the standing crowd of 37 is gone", %{fight: fight} do
      # (the capture, read as it is: the server's copy has the moves applied)
      path = Path.join(:code.priv_dir(:bezgelor_data), "data/creature_spawns.json")
      %{"zone_spawns" => zones} = path |> File.read!() |> Jason.decode!()

      defs =
        for zone <- zones,
            s <- zone["creature_spawns"] || [],
            s["creature_id"] in [@freebot, @guard],
            do: %{creature_id: s["creature_id"], position: s["position"]}

      assert Enum.count(defs, &(&1.creature_id == @freebot)) == 37
      left = DesignedSpawns.apply_moves(defs, 51)
      assert Enum.count(left, &(&1.creature_id == @freebot)) == 0

      for stream <- fight.streams do
        assert Enum.any?(
                 left,
                 &(&1.creature_id == @guard and List.to_tuple(&1.position) == stream.guard)
               )
      end
    end
  end
end
