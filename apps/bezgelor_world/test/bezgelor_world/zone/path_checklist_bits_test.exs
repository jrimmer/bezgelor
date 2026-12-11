defmodule BezgelorWorld.Zone.PathChecklistBitsTest do
  @moduledoc """
  OPERATIONS: Rockridge Recovery (path mission 3180, Explorer ActivateChecklist: PathExplorerActivate
  71, TargetGroup 8152, count 4), issue #1274: only the first Dead Explorer could be used.

  Each Dead Explorer (53484, 53504, 53505, 53506; designed spawns, one at each of the mission's
  locations) shows by prerequisite 23659: type 155 on the mission and type 107 compared NotEqual,
  which the client (WildStar64.exe 0x14049fff0) answers with the mission's objective flags
  `& (1 << the unit's QuestChecklistIdx)`. The spawns had no index (all read 0) and the server set
  the lowest clear bit, bit 0, at the first use: the client then took all four away.
  """
  use BezgelorDb.DataCase

  import Bitwise

  alias BezgelorWorld.Path.MemoryStore
  alias BezgelorWorld.Zone.{Creatures, PlayerPaths}

  @character_id 4_243_274
  @algoroc 13
  @rockridge_recovery 3180
  @dead_explorers [53_484, 53_504, 53_505, 53_506]

  setup do
    MemoryStore.reset(@character_id)
    on_exit(fn -> MemoryStore.reset(@character_id) end)
    :ok
  end

  defp explorer do
    character = %{
      id: @character_id,
      faction_id: 167,
      active_path: 3,
      level: 16,
      class: 1,
      race: 1
    }

    info = %{
      character: character,
      guid: 0x0100_0001,
      connection: self(),
      spells: %{abilities: [], action_set: []}
    }

    {info, _} = PlayerPaths.entered(Map.put(info, :path, PlayerPaths.load(character)), @algoroc)
    info
  end

  defp mission(info), do: info.path.missions[@rockridge_recovery]

  defp use(info, creature_id, unit, bit),
    do: info |> PlayerPaths.activated(creature_id, unit, bit) |> elem(0)

  test "the four Dead Explorers spawn with distinct checklist indices" do
    {:ok, defs, _designed} = Creatures.world_spawn_defs(51)
    indices = for d <- defs, d.creature_id in @dead_explorers, do: d.quest_checklist_idx

    assert length(indices) == 4
    assert indices |> Enum.uniq() |> length() == 4
    assert Enum.all?(indices, &(is_integer(&1) and &1 in 0..31))
  end

  test "using a Dead Explorer sets its own bit, and four complete the mission" do
    info = explorer()

    {info, _} = PlayerPaths.activated(info, 53_505, 0x2000_0002, 2)
    assert mission(info).objective_flags == 0b100

    {info, _} = PlayerPaths.activated(info, 53_484, 0x2000_0000, 0)
    assert mission(info).objective_flags == 0b101
    refute mission(info).completed

    {info, _} =
      Enum.reduce([{53_504, 1}, {53_506, 3}], {info, []}, fn {creature_id, bit}, {info, _} ->
        PlayerPaths.activated(info, creature_id, 0x2000_0000 + bit, bit)
      end)

    assert mission(info).objective_flags == 0b1111
    assert mission(info).completed
  end

  test "a unit's index above the count is its bit; a unit without one takes the lowest clear bit" do
    info = explorer()

    {info, _} = PlayerPaths.activated(info, 53_504, 0x2000_0009, 9)
    assert mission(info).objective_flags == 1 <<< 9

    {info, _} = PlayerPaths.activated(info, 53_506, 0x2000_000A, nil)
    assert mission(info).objective_flags == (1 <<< 9 ||| 1)
  end

  # Captured units can share an index (two of the five units of mission 3146 do).
  test "a unit whose bit another unit set still counts, from bit 31 down" do
    info = explorer()

    {info, _} = PlayerPaths.activated(info, 53_484, 0x2000_0000, 0)
    {info, _} = PlayerPaths.activated(info, 53_504, 0x2000_0001, 0)
    assert mission(info).objective_flags == (1 <<< 31 ||| 1)

    info = info |> use(53_505, 0x2000_0002, 0) |> use(53_506, 0x2000_0003, 0)
    assert mission(info).completed
  end
end
