defmodule BezgelorWorld.Instances.HolotableSpawnTest do
  @moduledoc """
  A merged Holotable change file reaches the game: the zone of an instance
  spawns what it adds, where it moves things, and not what it removes
  (docs/design/holotable.md).
  """
  use ExUnit.Case, async: false

  alias BezgelorData.Instances
  alias BezgelorWorld.Zone.{Creatures, InstanceHooks}

  @skullcano 1263
  @totem 32_664
  @tugga 24_493
  @was [508.51, -978.86, -367.9]

  setup do
    dir =
      Path.join(
        System.tmp_dir!(),
        "bezgelor_holotable_spawn_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(Path.join(dir, "skullcano"))
    Application.put_env(:bezgelor_data, :holotable_dir, dir)

    on_exit(fn ->
      Application.delete_env(:bezgelor_data, :holotable_dir)
      File.rm_rf!(dir)
      Instances.reload()
    end)

    %{dir: dir}
  end

  # The creatures a fresh normal instance of Skullcano spawns, as `{creature_id, position}`.
  defp spawned do
    state = %{
      zone_id: @skullcano,
      instance_id: 1,
      zone_data: %{instance: %{kind: :dungeon, difficulty: 0, defeated: []}},
      zone_creatures: Creatures.new(@skullcano)
    }

    {_count, creatures} = InstanceHooks.load_spawns(state)

    for {_guid, %{entity: %{creature_id: id}, spawn_position: position}} <- creatures.creatures,
        do: {id, position}
  end

  test "the zone spawns what a change file adds, moves and removes", %{dir: dir} do
    Instances.reload()
    before = spawned()
    assert {@tugga, List.to_tuple(@was)} in before
    refute Enum.any?(before, &match?({@totem, {510.0, _, _}}, &1))

    evidence = %{"seen" => "guess"}

    File.write!(
      Path.join([dir, "skullcano", "a.json"]),
      Jason.encode!(%{
        "format" => "bezgelor.holotable",
        "version" => 1,
        "instance" => "skullcano",
        "title" => "test",
        "changes" => [
          %{
            "op" => "add",
            "kind" => "spawn",
            "id" => "ht-world-1",
            "set" => %{"creature_id" => @totem, "position" => [510.0, -978.86, -370.0]},
            "evidence" => evidence
          },
          %{
            "op" => "update",
            "kind" => "spawn",
            "id" => "sk-tugga",
            "was" => %{"position" => @was},
            "set" => %{"position" => [505.0, -978.86, -366.0]},
            "evidence" => evidence
          }
        ]
      })
    )

    Instances.reload()
    changed = spawned()

    assert {@totem, {510.0, -978.86, -370.0}} in changed
    assert {@tugga, {505.0, -978.86, -366.0}} in changed
    refute {@tugga, List.to_tuple(@was)} in changed
    assert length(changed) == length(before) + 1

    [spawn] = Enum.filter(Instances.get("skullcano")["spawns"], &(&1["id"] == "ht-world-1"))

    File.write!(
      Path.join([dir, "skullcano", "b.json"]),
      Jason.encode!(%{
        "format" => "bezgelor.holotable",
        "version" => 1,
        "instance" => "skullcano",
        "title" => "test",
        "changes" => [
          %{
            "op" => "remove",
            "kind" => "spawn",
            "id" => "ht-world-1",
            "was" => Map.take(spawn, ["position"]),
            "evidence" => evidence
          }
        ]
      })
    )

    Instances.reload()
    assert length(spawned()) == length(before)
  end
end
