defmodule BezgelorWorld.Scripts.SpatialAnomalyTest do
  @moduledoc """
  "Spatial Anomaly" (4526): the anomaly flies up a cliff (`Scripts.Escorts`), and nothing let a
  player follow it: its green residue, which boosts the jump, was nowhere
  (`BezgelorWorld.Scripts.SpatialAnomaly`).
  """
  use BezgelorWorld.ScriptCase, async: false
  @moduletag :no_client_data
  @needs_client_data not BezgelorData.DataDir.available?() && "needs the extracted client data"

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Scripts.SpatialAnomaly

  @residue 14_014
  @soldier 0

  setup do
    id = 70_000 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)

    zone =
      start_zone(
        world_id: 426,
        instance_id: 800_000 + System.unique_integer([:positive]),
        scripts: [{:map, :all, SpatialAnomaly, nil}]
      )

    {:ok, id: id, zone: zone}
  end

  @tag skip: @needs_client_data
  test "the residue lies along the anomaly's way, from the wreckage up the cliff", %{zone: zone} do
    patches = SpatialAnomaly.patches()
    assert length(patches) == length(SpatialAnomaly.residue_nodes())
    {_, low, _} = hd(patches)
    {_, high, _} = List.last(patches)
    assert high - low > 30

    for p <- patches,
        do: assert([_ | _] = eventually(fn -> creatures_of(zone, @residue, p, 1.0) end, 3_000))
  end

  test "only a player on the quest who has investigated the wreckage follows the anomaly" do
    assert SpatialAnomaly.following?(1, [1, 0])
    refute SpatialAnomaly.following?(1, [0, 0])
    refute SpatialAnomaly.following?(2, [1, 1])
    refute SpatialAnomaly.following?(nil, nil)
  end

  @tag skip: @needs_client_data
  test "a player who is not on the quest gets no jump boost in a patch; catching the anomaly protects the fall",
       %{id: id, zone: zone} do
    [patch | _] = SpatialAnomaly.patches()

    guid =
      enter(zone, connection(),
        id: id,
        position: patch,
        character: [active_path: @soldier],
        health: 10_000
      )

    collect_packets(200)

    trigger(zone, "SpatialAnomaly", :on_timer, [:tick, nil])
    refute Enum.any?(collect_packets(600), &match?({:server_spell_start, _}, &1))

    trigger(zone, "SpatialAnomaly", :on_quest_state_change, [%{guid: guid}, 4526, 2, 1])
    assert await_spell_start([79_423], 2_000)
  end
end
