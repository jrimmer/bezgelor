defmodule BezgelorWorld.Instances.VeteranExpeditionLevelTest do
  @moduledoc """
  An expedition the client queues at level 50 (a MatchingGameMap of its world in a MatchingGameType with
  minLevel 50: the veteran queues 82 and 88) spawns its creatures at level 50 in a veteran run. Evil from the
  Ether and Outpost M-13 had no veteran level, so a veteran run spawned them at the normal level (23 and 14).
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Instances
  alias BezgelorWorld.Matching.Data, as: Matching
  alias BezgelorWorld.Zone.InstanceHooks

  defp level_50_worlds,
    do: for(m <- Matching.maps(), m.min_level == 50, into: MapSet.new(), do: m.world_id)

  test "every expedition queued at level 50 spawns its veteran creatures at level 50" do
    worlds = level_50_worlds()

    expeditions =
      for doc <- Instances.all(), doc["kind"] == "expedition", doc["world_id"] in worlds, do: doc

    # Evil from the Ether (3404) and Outpost M-13 (1319) among them.
    assert Enum.any?(expeditions, &(&1["world_id"] == 3404))
    assert Enum.any?(expeditions, &(&1["world_id"] == 1319))

    for doc <- expeditions do
      assert get_in(doc, ["level", "veteran_creature_level"]) == 50, doc["slug"]

      levels =
        for d <- InstanceHooks.spawn_defs(doc, :veteran),
            %{stat_id: 10, value: level} <- d.stat_overrides,
            do: level

      assert 50 in levels, doc["slug"]
    end
  end

  test "a veteran Evil from the Ether spawns at level 50, a normal one at 23" do
    doc = Instances.for_world(3404)

    level = fn difficulty ->
      for d <- InstanceHooks.spawn_defs(doc, difficulty),
          %{stat_id: 10, value: l} <- d.stat_overrides,
          uniq: true,
          do: l
    end

    assert 50 in level.(:veteran)
    refute 23 in level.(:veteran)
    assert 23 in level.(:normal)
  end
end
