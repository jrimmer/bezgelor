defmodule BezgelorWorld.SpawnOverlapTest do
  @moduledoc """
  Two spawns of one creature at one spot draw as two units flickering over each other
  (the Field Assignment Terminal in Thayd was reported that way; the cause turned out to
  be its missing ActivePropId, see `server_entity_create.ex`, but the data is checked all
  the same). `BezgelorWorld.Zone.SpawnOverlap` finds them; this keeps every world clean.
  """
  use ExUnit.Case, async: true

  alias BezgelorData.Store
  alias BezgelorWorld.Zone.{Creatures, SpawnOverlap}

  defp spawn_def(creature_id, position, extra \\ %{}) do
    Map.merge(%{creature_id: creature_id, position: position, entity_type: 0}, extra)
  end

  describe "overlaps/1" do
    test "a designed spawn within a metre of a captured one of its creature is the one dropped" do
      captured = spawn_def(100, [10.0, 0.0, 10.0])
      designed = spawn_def(100, [10.4, 0.0, 10.3], %{designed: true})

      assert [{^captured, ^designed, distance}] = SpawnOverlap.overlaps([designed, captured])
      assert_in_delta distance, 0.5, 0.001
    end

    test "a designed spawn further than a metre away, or of another creature, stays" do
      captured = spawn_def(100, [10.0, 0.0, 10.0])

      assert [] =
               SpawnOverlap.overlaps([
                 captured,
                 spawn_def(100, [11.5, 0.0, 10.0], %{designed: true})
               ])

      assert [] =
               SpawnOverlap.overlaps([
                 captured,
                 spawn_def(101, [10.0, 0.0, 10.0], %{designed: true})
               ])
    end

    test "two captures of one unit (within 5 cm) lose the later one; units 50 cm apart are two" do
      first = spawn_def(100, [10.0, 0.0, 10.0])
      twin = spawn_def(100, [10.0, 0.0, 10.02])
      stacked = spawn_def(100, [10.0, 0.5, 10.0])

      assert [{^first, ^twin, _}] = SpawnOverlap.overlaps([first, twin, stacked])
    end

    test "two spawns bound to different world props are two units, however close" do
      captured = spawn_def(100, [0.0, 0.0, 0.0], %{active_prop_id: 1_121_016})
      designed = spawn_def(100, [0.08, 0.0, 0.03], %{active_prop_id: 866_696, designed: true})
      assert [] = SpawnOverlap.overlaps([captured, designed])

      same_prop = spawn_def(100, [0.08, 0.0, 0.03], %{active_prop_id: 1_121_016, designed: true})
      assert [{^captured, ^same_prop, _}] = SpawnOverlap.overlaps([captured, same_prop])
    end

    test "a capture and a designed spawn of another entity type are still one place" do
      captured = spawn_def(100, [0.0, 0.0, 0.0], %{entity_type: 10})
      designed = spawn_def(100, [0.0, 0.0, 0.0], %{entity_type: 0, designed: true})
      assert [{^captured, ^designed, _}] = SpawnOverlap.overlaps([captured, designed])
    end
  end

  describe "reject_overlapping/1" do
    test "keeps one of two identical spawns, not none" do
      a = spawn_def(100, [5.0, 5.0, 5.0], %{id: 1})
      b = spawn_def(100, [5.0, 5.0, 5.0], %{id: 2})
      other = spawn_def(200, [5.0, 5.0, 5.0])

      assert {[^a, ^other], [{^a, ^b, +0.0}]} = SpawnOverlap.reject_overlapping([a, b, other])
    end
  end

  test "the Field Assignment Terminal of Thayd is one unit, bound to its prop of the client's world" do
    {:ok, defs, _designed} = Creatures.world_spawn_defs(51)

    assert [terminal] = Enum.filter(defs, &(&1.creature_id == 44_699))
    assert terminal.active_prop_id == 4_435_923

    {_count, cs} = Creatures.load_spawns(Creatures.new(51), [])
    assert [state] = for({_g, c} <- cs.creatures, c.entity.creature_id == 44_699, do: c)

    assert BezgelorProtocol.Packets.World.ServerEntityCreate.from_creature(state).active_prop_id ==
             4_435_923
  end

  test "no world spawns a creature twice in one place (captures, objects the zone spawns, designed spawns)" do
    overlaps =
      for zone <- Store.get_all_spawn_zones(),
          world_id = zone.world_id,
          {:ok, defs, _designed} <- [Creatures.world_spawn_defs(world_id)],
          {kept, dropped, distance} <- SpawnOverlap.overlaps(defs) do
        {world_id, kept.creature_id, dropped[:designed] == true, kept.position,
         Float.round(distance, 3)}
      end

    assert overlaps == [], "creatures spawned twice in one place: #{inspect(overlaps, limit: 20)}"
  end
end
