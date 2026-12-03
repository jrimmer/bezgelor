defmodule BezgelorWorld.Zone.InvisibleUnitsTest do
  @moduledoc """
  Units on the invisible model (Creature2ModelInfo `Art\\NPC\\InvisibleMan\\InvisibleMan.m3`)
  never swing at or aggro on a passer-by.

  Report 682: a level 3 Dominion Spellslinger in Crimson Isle (world 870, near -7935, -304)
  was killed by something invisible that the combat log named "Falling Rock", hitting with
  Slice and Slash. That is Creature2 24552 "M1058 - Invis Rock Fall Unit- Crimson Isle"
  (faction 218, level 6, 14 captured spawns, entity type 0), whose model 308 is the
  invisible one. The model sits in the NPC asset folder, so the auto-attack table gave it
  the humanoid fallback, the one-handed sword (Spell4 5960), and as a hostile unit it
  aggroed and swung. What the unit is for is a spell of its own: "M1058 - Rock Fall -
  Crimson Isle" (Spell4 40355, damage 30852) at the "M1058 - Rock Fall Target" units
  (Creature2 24553), which a script casts.

  These tests read the extracted auto-attack table: on data extracted before the rule in
  tools/tbl_extractor `transform_creature_auto_attacks` (INVISIBLE_MODEL_ASSETS) they
  fail until the table is extracted again.
  """
  use ExUnit.Case, async: true

  alias BezgelorCore.{AI, Entity}
  alias BezgelorData.Store
  alias BezgelorWorld.Faction
  alias BezgelorWorld.Zone.CreatureCombat

  @crimson_isle 870
  @rock_fall_unit 24_552
  @dominion 166
  @non_player 0

  defp rock_fall_unit(opts \\ []) do
    state = %{
      entity: %Entity{
        guid: 1,
        type: :creature,
        creature_id: @rock_fall_unit,
        level: 6,
        health: 100,
        max_health: 100
      },
      ai: AI.new({0.0, 0.0, 0.0}),
      spawn_def: %{faction1: 218, faction2: 218, entity_type: @non_player}
    }

    if opts[:scripted], do: Map.put(state, :script_flags, %{}), else: state
  end

  # The owner's experiment: a level 3 Dominion character standing beside it.
  defp dominion_level_3,
    do: %{
      10 => %{
        position: {3.0, 0.0, 0.0},
        hit_radius: 1.0,
        faction: @dominion,
        level: 3,
        alive?: true,
        connection: nil
      }
    }

  test "the captured Crimson Isle rock fall unit is the one of report 682" do
    {:ok, zone} = Store.get_creature_spawns(@crimson_isle)
    spawns = Enum.filter(zone.creature_spawns, &(&1.creature_id == @rock_fall_unit))
    assert spawns != []

    assert Enum.all?(
             spawns,
             &((&1.entity_type || @non_player) == @non_player and &1.faction1 == 218)
           )

    assert Faction.disposition(218, @dominion) == :hostile
  end

  test "the rock fall unit has no auto-attack and does not aggro on a level 3 Dominion player" do
    assert CreatureCombat.auto_attacks(@rock_fall_unit) == []
    refute CreatureCombat.combatant?(rock_fall_unit())

    assert CreatureCombat.aggro_target(rock_fall_unit(), dominion_level_3(), {0.0, 0.0, 0.0}) ==
             nil

    # The control: the same unit run by a script fights as its script says, so the
    # player is in range and hostile to it.
    assert CreatureCombat.aggro_target(
             rock_fall_unit(scripted: true),
             dominion_level_3(),
             {0.0, 0.0, 0.0}
           ) == 10
  end

  test "no spawned unit described as invisible swings at players" do
    # The Creature2 descriptions are the designers' own words; the rule is on the model.
    swinging =
      for zone <- Store.get_all_spawn_zones(),
          spawn <- Map.get(zone, :creature_spawns, []),
          (Map.get(spawn, :entity_type) || @non_player) == @non_player,
          creature_id = spawn.creature_id,
          {:ok, %{description: description}} <- [Store.get(:creatures, creature_id)],
          is_binary(description) and description =~ ~r/\binvis(ible)? unit\b/i,
          CreatureCombat.auto_attacks(creature_id) != [],
          uniq: true,
          do: {creature_id, description}

    assert swinging == [],
           "#{length(swinging)} invisible units swing: #{inspect(Enum.take(swinging, 20))}"
  end
end
