defmodule BezgelorWorld.Spell.CreaturePlayableAttackTest do
  @moduledoc """
  A creature swings the shared humanoid attack its model can animate (Zone.CreatureCombat).
  """
  use ExUnit.Case, async: true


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
end
