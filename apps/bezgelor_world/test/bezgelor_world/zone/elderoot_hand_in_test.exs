defmodule BezgelorWorld.Zone.ElderootHandInTest do
  @moduledoc """
  Production reports 45, 94, 104 and 111 (quest 6302 "Waking Elderoot", Everstar Grove): the
  player uses the Elderoot Espernetic Interface, the quest is ready to hand in, its map marker is
  the interface itself (Quest2 WorldLocation2IdReceiver 21407), and nobody stands there: the
  receiver the client shows for this hand-in, the Mini Holo Elderoot (Creature2 72021,
  visibility prerequisite 38934: 6302 achieved or completed, 8784 not yet), had no spawn, and
  Elderoot himself (36247) stands 33 m off at the receiver location of the quest after it.
  `tools/designed_spawns/generate.py` now places a receiver whose visibility prerequisite names
  the quest at the quest's receiver location. A player sees it only once the interface is used
  (`BezgelorWorld.Zone.VisibilityGates`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorData.Store
  alias BezgelorWorld.DesignedSpawns
  alias BezgelorWorld.Quest.{MemoryStore, QuestLog, Relations}
  alias BezgelorWorld.Zone.VisibilityGates

  @waking_elderoot 6302
  @mini_holo 72_021
  @elderoot 36_247
  @receiver_location 21_407

  setup_all do
    {:ok, wl} = Store.get(:world_locations, @receiver_location)
    {:ok, at: {wl.position0, wl.position1, wl.position2}}
  end

  test "the Mini Holo is one of the quest's receivers and its gate is one the server applies" do
    assert @mini_holo in Relations.receivers(@waking_elderoot)
    assert VisibilityGates.gate(@mini_holo) == 38_934
  end

  test "a receiver stands at the quest's receiver location", %{at: at} do
    spawns = DesignedSpawns.for_world(990)

    assert [holo] = Enum.filter(spawns, &(&1.creature_id == @mini_holo))
    assert holo.quest_id == @waking_elderoot
    assert dist(List.to_tuple(holo.position), at) <= 10.0
    # Elderoot stands where 7540 is handed in, too far to be where the marker points.
    assert [elderoot] = Enum.filter(spawns, &(&1.creature_id == @elderoot))
    assert dist(List.to_tuple(elderoot.position), at) > 10.0
  end

  describe "in the zone" do
    setup %{at: at} do
      id = 72_700 + System.unique_integer([:positive])
      MemoryStore.reset(id)
      on_exit(fn -> MemoryStore.reset(id) end)

      zone = start_zone(world_id: 990, instance_id: 850_000 + System.unique_integer([:positive]))
      {:ok, id: id, zone: zone, spot: at}
    end

    test "the holo shows once the interface is used, not before", %{id: id, zone: zone, spot: spot} do
      [holo] = holos(zone, spot)
      conn = connection()
      guid = enter(zone, conn, id: id, position: spot, character: [level: 3, faction_id: 166])

      {:ok, _} = Instance.quest_command(zone, guid, {:add, @waking_elderoot})
      assert MapSet.member?(Instance.hidden_units(zone, guid), holo.entity.guid)

      {:ok, _} = Instance.quest_command(zone, guid, {:complete, @waking_elderoot})
      refute MapSet.member?(Instance.hidden_units(zone, guid), holo.entity.guid)
    end
  end

  test "the gate reads the quest's state" do
    {:ok, info} = BezgelorWorld.Quest.Info.get(@waking_elderoot)
    goals = Enum.map(info.objectives, &BezgelorWorld.Quest.Info.max_progress/1)
    log = fn state -> QuestLog.new([%{id: @waking_elderoot, state: state, flags: 2, objectives: goals, reset: nil}]) end

    refute VisibilityGates.shown?(38_934, QuestLog.new([]))
    refute VisibilityGates.shown?(38_934, log.(QuestLog.state(:accepted)))
    assert VisibilityGates.shown?(38_934, log.(QuestLog.state(:achieved)))
  end

  defp holos(zone, spot) do
    zone
    |> Instance.creatures_in_range(spot, 10.0, true)
    |> Enum.filter(&(&1.entity.creature_id == @mini_holo))
  end

  defp dist({ax, ay, az}, {bx, by, bz}),
    do: :math.sqrt(:math.pow(ax - bx, 2) + :math.pow(ay - by, 2) + :math.pow(az - bz, 2))
end
