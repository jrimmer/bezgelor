defmodule BezgelorWorld.Spell.ReportedFixesTest do
  @moduledoc """
  Fixes from player reports and the follow-up audit (2026-12-02), with the client's own tables:

    * proc trigger 87 (the holder's vital changed) and a proc's own condition (dataBits06):
      Augmented Blade turns off under 250 Kinetic Energy;
    * the press that turns a toggle off skips the cost of turning it on;
    * prerequisite type 60 (an aura's stack count), unhandled "not equal" conditions holding,
      and type 108 (positional cones: where the caster stands round its target);
    * DistributedDamage: the units a row hits share its damage (Warrior Rive).
  """
  use ExUnit.Case, async: true

  alias BezgelorCore.Telegraph
  alias BezgelorWorld.Spell.{Caster, PlayerProperties, Prerequisite, Procs}

  @pos {100.0, 0.0, 100.0}
  @yaw 1.5
  @warrior 1

  defp player(level, extra) do
    Map.merge(
      %{
        guid: 0x2000_0001,
        type: :player,
        entity_type: 20,
        class: @warrior,
        race: 1,
        sex: 0,
        position: @pos,
        rotation: {@yaw, 0.0, 0.0},
        hit_radius: 1.0,
        faction: 166,
        level: level,
        health: 1_000,
        max_health: 5_000,
        shield: 0,
        max_shield: 0,
        properties: PlayerProperties.base(@warrior, level) |> Map.put(35, 300.0),
        alive?: true,
        vitals: %{},
        auras: [],
        abilities: [],
        action_set: []
      },
      extra
    )
  end

  defp creature(n, position) do
    %{
      guid: 0x4000_0000 + n,
      type: :creature,
      entity_type: 0,
      position: position,
      rotation: {0.0, 0.0, 0.0},
      hit_radius: 1.0,
      faction: 171,
      level: 24,
      health: 1_000_000,
      max_health: 1_000_000,
      shield: 0,
      max_shield: 0,
      properties: %{},
      alive?: true
    }
  end

  defp ahead(distance, degrees_left \\ 0),
    do:
      Telegraph.point_for_telegraph(
        @pos,
        @yaw + :math.pi() / 2 + degrees_left * :math.pi() / 180,
        distance
      )

  defp world(units) do
    counter = :counters.new(1, [])

    %{
      units_near: fn _position, _radius -> units end,
      unit: fn guid -> Enum.find(units, &(&1.guid == guid)) end,
      random: fn
        95, 103 -> 100
        1, 10_000 -> 9_999
        low, _high -> low
      end,
      effect_id: fn ->
        :counters.add(counter, 1, 1)
        :counters.get(counter, 1)
      end
    }
  end

  defp flat(actions),
    do:
      Enum.flat_map(actions, fn
        {:impact, _, _, landed, _} -> landed
        a -> [a]
      end)

  describe "proc trigger 87 (vital changed) and a proc's condition" do
    # Augmented Blade's KE drain (79753) holds this proc: cast 57357 "Spell Remove" when the
    # Kinetic Energy is under 250 (condition 37374).
    @turn_off %{
      effect_unique_id: 1,
      spell4_id: 79753,
      caster_guid: 0x2000_0001,
      proc: %{
        trigger: 87,
        spell4_id: 57357,
        chance: 1.0,
        target: 9,
        cooldown_ms: 250,
        charges: 0,
        condition: 37374,
        ready_at: nil
      }
    }

    test "Augmented Blade turns off under 250 Kinetic Energy, not above" do
      auras = %{1 => @turn_off}
      always = fn -> 0.0 end

      {_, _, casts} =
        Procs.fire(auras, :vital_changed, 0x2000_0001, nil, 0,
          unit: player(24, %{vitals: %{6 => 100}}),
          random: always
        )

      assert [{0x2000_0001, %{spell4_id: 57357}}] = casts

      {_, _, casts} =
        Procs.fire(auras, :vital_changed, 0x2000_0001, nil, 0,
          unit: player(24, %{vitals: %{6 => 600}}),
          random: always
        )

      assert casts == []
    end

    test "a vital-changed proc isn't used up" do
      {auras, _, _} =
        Procs.fire(%{1 => @turn_off}, :vital_changed, 0x2000_0001, nil, 0,
          unit: player(24, %{vitals: %{6 => 100}}),
          random: fn -> 0.0 end
        )

      assert Map.has_key?(auras, 1)
    end
  end

  describe "a toggle's turn-off press" do
    # Augmented Blade (base 30896, rank 1 Spell4 46935) costs 250 Kinetic Energy to turn on.
    test "goes through at low Kinetic Energy while the blade is on; turning it on still needs 250" do
      low_on = player(24, %{vitals: %{6 => 100}, auras: [46935]})
      {_c, actions} = Caster.cast(Caster.new(), %{spell4_base_id: 30896}, low_on, 0)
      refute Enum.any?(actions, &match?({_, :server_spell_cast_result, _}, &1))
      assert Enum.any?(actions, &match?({:schedule, _, _}, &1))

      low_off = player(24, %{vitals: %{6 => 100}})
      {_c, actions} = Caster.cast(Caster.new(), %{spell4_base_id: 30896}, low_off, 0)
      assert Enum.any?(actions, &match?({_, :server_spell_cast_result, _}, &1))
    end

    test "removes the blade and its Kinetic Energy drain, and puts nothing back" do
      # On: the blade's lifesteal (46935) and the drain (79753), Kinetic Energy to spare.
      on = player(24, %{vitals: %{6 => 600}, auras: [46935, 79753]})

      actions =
        run_all(Caster.new(), Caster.cast(Caster.new(), %{spell4_base_id: 30896}, on, 0), on)

      removed = for {:remove_auras, _guid, what, :removed, _} <- actions, do: what
      assert {:spell4_base, 30896} in removed
      assert {:spell4, 79753} in removed
      refute Enum.any?(actions, &match?({:apply_aura, _, %{spell4_id: 79753}}, &1))
    end

    test "is never pressed again by a held key (a tap longer than 200 ms turned it back on)" do
      assert {%{held: held}, []} = Caster.hold_key(Caster.new(), %{spell4_base_id: 30896}, 0)
      assert held == %{}

      # Any other ability still repeats while held.
      {:ok, %{base_spell_id: rive}} = BezgelorData.Store.get(:spells, 88012)

      assert {_, [{:schedule_held, 200, ^rive}]} =
               Caster.hold_key(Caster.new(), %{spell4_base_id: rive}, 0)
    end
  end

  # Every cast the actions schedule, run in turn (proxies included), with all their actions.
  defp run_all(_c, {c, actions}, unit), do: run_all(c, actions, unit, 0, actions)

  defp run_all(c, actions, unit, depth, acc) when depth < 6 do
    Enum.reduce(for({:schedule, at, id} <- actions, do: {at, id}), {c, acc}, fn {at, id},
                                                                                {c, acc} ->
      {c, more} = Caster.execute(c, id, unit, at, world([unit]))
      more = flat(more)
      {c, acc} = {c, acc ++ more}
      {c, run_all(c, more, unit, depth + 1, acc)}
    end)
    |> elem(1)
  end

  defp run_all(_c, _actions, _unit, _depth, acc), do: acc

  describe "prerequisites" do
    test "type 60 compares an aura's stack count (7667: < 2, 7668: = 2 of Spell4 29994)" do
      two = player(24, %{aura_stacks: %{29994 => 2}})
      one = player(24, %{aura_stacks: %{29994 => 1}})
      assert Prerequisite.met?(7668, two)
      refute Prerequisite.met?(7667, two)
      assert Prerequisite.met?(7667, one)
    end

    test "an unhandled \"not equal\" condition holds and its \"equal\" fails (type 56)" do
      unit = player(24, %{})
      refute 56 in Prerequisite.handled_types()
      assert Prerequisite.met?(11_176, unit)
      refute Prerequisite.met?(4_016, unit)
    end
  end

  describe "positional prerequisites (type 108, DB/PositionalRequirement.tbl)" do
    # A point `degrees` round from straight behind the unit at @pos facing @yaw (a unit faces
    # atan2(dx, dz) = yaw + pi, so straight behind is the bearing yaw).
    defp around(degrees) do
      {x, y, z} = @pos
      a = @yaw + degrees * :math.pi() / 180
      %{guid: 7, position: {x + 3.0 * :math.sin(a), y, z + 3.0 * :math.cos(a)}}
    end

    test "7295 / 7296: the caster within the target's 90-degree rear cone (row 1), or not" do
      target = player(24, %{})
      assert Prerequisite.met?(7_295, target, around(0))
      assert Prerequisite.met?(7_295, target, around(-40))
      refute Prerequisite.met?(7_295, target, around(90))
      refute Prerequisite.met?(7_295, target, around(180))
      refute Prerequisite.met?(7_296, target, around(0))
      assert Prerequisite.met?(7_296, target, around(180))
      # With no other unit "=" fails and "!=" holds.
      refute Prerequisite.met?(7_295, target)
      assert Prerequisite.met?(7_296, target)
    end

    test "Stalker Stagger's 5734 / 5735: the caster within the target's 140-degree front (row 53)" do
      target = player(24, %{})
      assert Prerequisite.met?(5_734, target, around(180))
      refute Prerequisite.met?(5_734, target, around(0))
      assert Prerequisite.met?(5_735, target, around(0))
      assert Prerequisite.handled?(5_734)
    end
  end

  describe "corpses (Zone.SceneProps)" do
    alias BezgelorWorld.Zone.SceneProps

    test "a corpse a quest uses never starts a fight; a plain corpse is a prop; a live creature is unchanged" do
      # Fallen Soldier (Northern Wilds "Flavor NPC", Exile 171, attacked a Dominion player): it has
      # an activate text, so it stays usable and only stops aggroing.
      assert %{corpse: true} = SceneProps.mark(%{}, 12579)
      # Dead Falkrin is usable (a path unit): a corpse too.
      assert %{corpse: true} = SceneProps.mark(%{}, 22369)
      # Corpses with nothing to use are props (never attackable).
      for id <- [51_322, 35_513, 31_855] do
        assert Map.get(SceneProps.mark(%{}, id), :scene_prop) ||
                 Map.get(SceneProps.mark(%{}, id), :corpse)
      end

      assert Enum.any?(
               [51_322, 35_513, 31_855],
               &match?(%{scene_prop: true}, SceneProps.mark(%{}, &1))
             )

      # Yeti Snowstalker: a creature like any other.
      assert SceneProps.mark(%{}, 51126) == %{}
    end

    test "the corpse rule reads the designers' descriptions" do
      assert SceneProps.row_corpse?(%{description: "[CORPSE] Rusthorn Runner - Grimvault - T1"})

      assert SceneProps.row_corpse?(%{
               description: "Fallen Soldier - Northern Wilds - Flavor NPC"
             })

      refute SceneProps.row_corpse?(%{description: "Deadly Desolate Peep - D2 - Grimvault"})
      # The Explorer event avalanches aren't spawned; a yeti is.
      assert SceneProps.unrun_event?(15_615)
      assert SceneProps.unrun_event?(26_621)
      refute SceneProps.unrun_event?(51_126)
      # No label, but a corpse word: the Landing Site's Dead Crash Victims fought back when hit.
      assert SceneProps.row_corpse?(%{
               description: "Dead Crash Survivor - Northern Wilds - Human"
             })

      assert Map.get(SceneProps.mark(%{}, 50_717), :scene_prop) ||
               Map.get(SceneProps.mark(%{}, 50_717), :corpse)

      # Said only in the name players see ("Murgh Smasher Corpse").
      assert SceneProps.row_corpse?(%{
               description: "Murgh Smasher - Fodder - Unarmed",
               localizedTextIdName: 0
             }) == false

      assert Map.get(SceneProps.mark(%{}, 48_567), :scene_prop) ||
               Map.get(SceneProps.mark(%{}, 48_567), :corpse)

      refute SceneProps.row_corpse?(%{
               description: "Fallen Sigil of Pain - Invisible Unit - Dungeon"
             })
    end
  end

  describe "a creature's attack its model can animate" do
    alias BezgelorWorld.Zone.CreatureCombat

    test "the Granok Mercenaries and Crash Survivors swing the 2H attack, not the 1H Sword they can't play" do
      # Their models (Granok model 7, human model 9) have no animation for the shared 1H Sword
      # attack 5960; the shared 2H attack 32867 plays (hit at 634 / 633 ms).
      # Their displays and outfits hold no weapon (Creature2DisplayInfo: body parts; Creature2OutfitInfo:
      # armour), so the unarmed attack 5649 (hit at 767 / 467 ms), not a 2H swing on empty hands.
      assert [5_649 | _] = CreatureCombat.auto_attacks(13_684, 26_054)
      assert [5_649 | _] = CreatureCombat.auto_attacks(11_172, 26_011)
      # Without a display, as before; a family's own attack is left alone (the yetis').
      assert [5_960 | _] = CreatureCombat.auto_attacks(13_684)
      assert [33_251 | _] = CreatureCombat.auto_attacks(51_126, 24_971)
    end
  end

  describe "a creature's damage row with nothing to compute from" do
    alias BezgelorWorld.Spell.DamageCalculator

    # No parameter, a zero multiplier and base: 0 whatever the caster's stats.
    @parameterless %{effectType: 8, damageType: 0, dataBits00: 0, dataBits01: 0}

    test "hits as hard as the creature's auto-attack times 1.5; a player's still deals 0" do
      yeti =
        Map.merge(creature(1, @pos), %{
          creature_id: 51_126,
          level: 3,
          properties: BezgelorWorld.CreatureProperties.properties(51_126, 3)
        })

      me = player(24, %{})
      fixed = fn _low, high -> high - 1 end

      expected = DamageCalculator.auto_attack_damage(yeti, me)
      assert expected > 0

      assert {:hit, %{raw_damage: ^expected}} =
               DamageCalculator.calculate(yeti, me, @parameterless, random: fixed)

      assert {:hit, %{raw_damage: 0}} =
               DamageCalculator.calculate(me, yeti, @parameterless, random: fixed)
    end
  end

  describe "DistributedDamage (Warrior Rive, 88012)" do
    defp rive(mobs) do
      me = player(24, %{})
      {c, actions} = Caster.cast(Caster.new(), %{spell4_id: 88012}, me, 0)
      [{at, id}] = for {:schedule, at, id} <- actions, do: {at, id}
      {_c, actions} = Caster.execute(c, id, me, at, world([me | mobs]))
      for {:damage, guid, n} <- flat(actions), do: {guid, n}
    end

    test "the units it hits share its damage" do
      [{_, alone}] = rive([creature(1, ahead(2.0))])
      assert alone > 0

      shared = rive([creature(1, ahead(2.0)), creature(2, ahead(2.0, 10))])
      assert length(shared) == 2
      for {_, n} <- shared, do: assert(abs(n - alone / 2) <= 1)
    end
  end
end
