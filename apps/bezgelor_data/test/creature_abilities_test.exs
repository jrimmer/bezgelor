defmodule BezgelorData.CreatureAbilitiesTest do
  @moduledoc """
  The creature ability lists (`BezgelorData.CreatureAbilities`): the archived
  retail lists (Jabbithole) and the designed overrides, read from files.
  """
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorData.CreatureAbilities

  setup do
    dir = Path.join(System.tmp_dir!(), "creature_abilities_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    {:ok, dir: dir}
  end

  defp write(dir, name, doc) do
    path = Path.join(dir, name)
    File.write!(path, Jason.encode!(doc))
    path
  end

  defp reference(dir, creatures),
    do: write(dir, "jabbithole_creatures.json", %{"creatures" => creatures})

  defp designed(dir, creatures),
    do: write(dir, "creature_abilities.json", %{"creatures" => creatures})

  defp fact(ids),
    do: %{
      "value" => Enum.map(ids, &%{"spell4_id" => &1, "name" => "Ability #{&1}"}),
      "source" => "https://web.archive.org/web/20150101000000/http://www.jabbithole.com/npcs/x",
      "provenance" => "reference"
    }

  test "the archived lists are read by Creature2 id", %{dir: dir} do
    ref =
      reference(dir, %{
        "11441" => %{"name" => "Snowstalker", "abilities" => fact([3943, 7935])},
        "200" => %{"name" => "No abilities", "abilities" => fact([])},
        "300" => %{"name" => "Level only", "level" => %{"value" => 3}}
      })

    index = CreatureAbilities.build(Path.join(dir, "absent.json"), ref)

    assert index == %{11441 => {:reference, [3943, 7935]}}
  end

  test "a designed entry replaces the archived list; an empty one turns abilities off", %{
    dir: dir
  } do
    ref =
      reference(dir, %{
        "1" => %{"abilities" => fact([10, 11])},
        "2" => %{"abilities" => fact([20])},
        "3" => %{"abilities" => fact([30])}
      })

    des =
      designed(dir, %{
        "2" => %{"abilities" => [21, 22, 21], "provenance" => "guess", "basis" => "test"},
        "3" => %{"abilities" => [], "provenance" => "guess", "basis" => "test"},
        "4" => %{"abilities" => [40], "provenance" => "guess", "basis" => "test"}
      })

    index = CreatureAbilities.build(des, ref)

    assert index[1] == {:reference, [10, 11]}
    assert index[2] == {:designed, [21, 22]}
    assert index[3] == {:designed, []}
    assert index[4] == {:designed, [40]}
  end

  test "missing files and bad ids give nothing", %{dir: dir} do
    assert CreatureAbilities.build(Path.join(dir, "a.json"), Path.join(dir, "b.json")) == %{}

    des =
      designed(dir, %{
        "x" => %{"abilities" => [1]},
        "0" => %{"abilities" => [2]},
        "5" => %{"abilities" => [0, -1, "7", 8]}
      })

    assert CreatureAbilities.build(des, Path.join(dir, "b.json")) == %{5 => {:designed, [8]}}
  end

  test "the shipped override file is valid and its entries carry provenance" do
    path = Path.join([:code.priv_dir(:bezgelor_data), "data", "creature_abilities.json"])
    doc = path |> File.read!() |> Jason.decode!()

    assert doc["schema"] == "bezgelor.creature_abilities.v1"
    assert is_map(doc["creatures"])

    for {id, entry} <- doc["creatures"] do
      assert {n, ""} = Integer.parse(id)
      assert n > 0
      assert is_list(entry["abilities"])
      assert entry["provenance"] in ~w(reference derived guess), "creature #{id}: provenance"
      assert is_binary(entry["basis"]) and entry["basis"] != "", "creature #{id}: basis"
    end
  end
end
