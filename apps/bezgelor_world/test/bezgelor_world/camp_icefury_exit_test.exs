defmodule BezgelorWorld.CampIcefuryExitTest do
  @moduledoc """
  The way out of the Northern Wilds, "More Important Than Revenge" (3963, objective 5201;
  production reports 47, 53, 58, 59, 85, 89, 141; bez-ujtb): the Dominion ships of Camp Icefury
  are in the world, and using their controls takes the player to Tremor Ridge in Algoroc.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.ObjectiveTeleports
  alias BezgelorWorld.Zone.Creatures

  @ship_controls 27196
  @cruisers [20990, 20991]
  # The camp's one craft: a small Dominion attack ship, 'Imperial Fighter - Wilderrun' (the cruisers were huge and
  # creature 8398's model file is not in the client's archive, owner retests 2026-11-30).
  @fighter 50_464
  @fighter_display 27_843
  # Dropships whose model file the client does not have: nothing to draw.
  @modelless [8398, 8589]
  @thokov 13_147

  defp log(quests),
    do: %{
      quests:
        Map.new(quests, fn {id, objectives} -> {id, %{state: 1, objectives: objectives}} end)
    }

  defp dist([ax, ay, az], [bx, by, bz]),
    do: :math.sqrt((ax - bx) ** 2 + (ay - by) ** 2 + (az - bz) ** 2)

  test "using the ship controls (5201) takes the player to Tremor Ridge, where the quest is handed in" do
    assert [entry] = ObjectiveTeleports.completed(log([{3963, [0]}]), log([{3963, [1]}]))
    assert entry.objective == 5201
    # Algoroc (world 51, zone 23): the quest's "Report to Deadeye Brightland at Tremor Ridge".
    assert entry.to.world_id == 51
    assert entry.to.world_zone == 23

    {:ok, defs, _} = Creatures.world_spawn_defs(51)
    assert [brightland | _] = for(d <- defs, d.creature_id == 16_622, do: d)

    {x, y, z} = entry.to.position
    assert dist([x, y, z], brightland.position) < 5.0

    # Nobody else is moved: not before the step, not another quest.
    assert ObjectiveTeleports.completed(log([{3963, [0]}]), log([{3963, [0]}])) == []
    assert ObjectiveTeleports.completed(nil, nil) == []
  end

  test "one small Dominion craft and one set of ship controls stand in Camp Icefury, the craft clear of the panel, with its model" do
    {:ok, defs, designed} = Creatures.world_spawn_defs(426)
    controls = for d <- defs, d.creature_id == @ship_controls, do: d.position
    # The capture holds two control units; the second is retired (the owner's "duplicate panels").
    assert length(controls) == 1

    # No cruiser: the transport models were far too big (owner retest, round 2).
    assert for(d <- defs, d.creature_id in @cruisers, do: d) == []

    # The owner read the camp as a one-ship landing area: one craft.
    assert for(d <- defs, d.creature_id in @modelless, do: d) == []
    assert [ship] = for(d <- defs, d.creature_id == @fighter, do: d)
    assert ship in designed
    assert ship.display_info == @fighter_display
    assert ship.designed

    # Near the controls, but not on top of them: the panel stays in view and in reach.
    for c <- controls do
      assert dist(c, ship.position) > 8.0
      assert dist(c, ship.position) < 25.0
    end
  end

  test "the craft is one a client draws: the same creature and display are captured in the world, with the scenery faction" do
    {:ok, defs, _} = Creatures.world_spawn_defs(22)

    # A captured spawn of the same creature (Auroria's Fort Vigilance flavor fighter) carries this display.
    assert captured =
             Enum.find(defs, &(&1.creature_id == @fighter and not Map.get(&1, :designed, false)))

    assert captured.display_info == @fighter_display

    {:ok, defs426, _} = Creatures.world_spawn_defs(426)
    assert [ship] = for(d <- defs426, d.creature_id == @fighter, do: d)
    assert {ship.faction1, ship.faction2} == {captured.faction1, captured.faction2}
  end

  test "nobody hostile waits where the exit lands: Captain Thokov stands apart from Deadeye Brightland" do
    assert [entry] = ObjectiveTeleports.completed(log([{3963, [0]}]), log([{3963, [1]}]))
    {x, y, z} = entry.to.position

    {:ok, defs, _} = Creatures.world_spawn_defs(51)

    # Thokov (kill target of quest 3770) was placed 6 m from Brightland, so arriving Exiles were attacked.
    assert [thokov] = for(d <- defs, d.creature_id == @thokov, do: d)
    assert dist([x, y, z], thokov.position) > 30.0

    # No hostile (Deadstar, faction 797) designed spawn within 30 m of the landing.
    hostile =
      for d <- defs, Map.get(d, :designed), d.faction1 == 797, dist([x, y, z], d.position) <= 30.0, do: d.creature_id

    assert hostile == []
  end
end
