defmodule BezgelorWorld.Zone.CreatureRespawnDelayTest do
  @moduledoc "Per-creature respawn delays (creature_respawns.json): `Respawn.for_creature/4`."
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorData.CreatureRespawns
  alias BezgelorWorld.Zone.Respawn

  @placeholder 300_000

  test "a listed creature with the placeholder time comes back after its own delay" do
    assert CreatureRespawns.get(12_836) == 22_668
    assert Respawn.for_creature(@placeholder, 1, 12_836, fn lo, _ -> lo end) == 22_668
  end

  test "an unlisted creature keeps its rank's range" do
    random = fn lo, _ -> lo end
    assert CreatureRespawns.get(1) == nil
    assert Respawn.for_creature(@placeholder, 1, 1, random) == Respawn.delay(@placeholder, 1, random)
    assert Respawn.for_creature(@placeholder, 1, nil, random) == Respawn.delay(@placeholder, 1, random)
  end

  test "a spawn with its own time keeps it" do
    assert Respawn.for_creature(60_000, 1, 12_836, fn lo, _ -> lo end) == 60_000
  end

  test "the entries whose spawns carry their own time are not in the file" do
    for id <- [26_047, 26_049], do: assert(CreatureRespawns.get(id) == nil)
  end
end
