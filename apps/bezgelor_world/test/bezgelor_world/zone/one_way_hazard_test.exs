defmodule BezgelorWorld.Zone.OneWayHazardTest do
  @moduledoc """
  A listed hazard (the Whitevale avalanche) leaves when its one-way path ends; any other unit on a
  one-way path stays where it ends.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  alias BezgelorCore.{AI, Spline}
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  @pos {1000.0, 10.0, 1000.0}
  @avalanche 26_621
  # A Thayd off-loader on a one-way path in the captured spawns.
  @off_loader 26_554

  setup do
    world_id = 960_000 + System.unique_integer([:positive])
    {:ok, _} = InstanceSupervisor.start_instance(world_id, 1, %{id: world_id, name: "Slope"})
    on_exit(fn -> InstanceSupervisor.stop_instance(world_id, 1) end)
    {:ok, zone: {world_id, 1}, world_id: world_id}
  end

  defp runner(ctx, creature_id) do
    guid = spawn_creature(ctx.world_id, ahead(@pos, 0.0, 10.0), creature_id: creature_id, faction: 219)
    # A short straight table spline run once (mode 0), as the captured spawns have it.
    nodes =
      for d <- [8.0, 10.0, 12.0, 14.0],
          do: %{position: ahead(@pos, 0.0, d), delay: 0.0, frame_time: 0.0}

    {:ok, spline} = Spline.new(1, nodes, 1, 0, 8.0)

    :ok =
      Instance.update_creature(ctx.zone, guid, fn c ->
        %{c | ai: AI.new(ahead(@pos, 0.0, 10.0), patrol_spline: spline, patrol_spline_elapsed: 0.0)}
      end)

    guid
  end

  defp gone?(zone, guid) do
    c = Instance.get_creature(zone, guid) || flunk("the creature is not in the zone")
    AI.dead?(c.ai) or Map.get(c, :despawned, false)
  end

  test "the avalanche leaves at the end of its path", ctx do
    enter_player(ctx.zone, 1, position: @pos, health: 100_000)
    guid = runner(ctx, @avalanche)

    eventually(fn -> gone?(ctx.zone, guid) end, 15_000, "the avalanche stayed at the end of its path")
  end

  test "another unit on a one-way path stays", ctx do
    enter_player(ctx.zone, 2, position: @pos, health: 100_000)
    guid = runner(ctx, @off_loader)

    Process.sleep(5_000)
    refute gone?(ctx.zone, guid)
  end
end
