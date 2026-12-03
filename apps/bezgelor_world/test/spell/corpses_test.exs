defmodule BezgelorWorld.Spell.CorpsesTest do
  @moduledoc """
  Corpses spawned as creatures (Zone.SceneProps): they never start a fight; the ones with
  nothing to use are scene props.
  """
  use ExUnit.Case, async: true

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
end
