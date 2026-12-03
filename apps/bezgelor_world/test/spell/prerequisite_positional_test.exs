defmodule BezgelorWorld.Spell.PrerequisitePositionalTest do
  @moduledoc """
  Prerequisite types 108 (PositionalRequirement: where the other unit stands round the unit) and
  60 (the stacks of an aura that the other unit put on the unit), and which target prerequisites
  the caster checks (`Prerequisite.handled?/1`).

  Type 108 reads PositionalRequirement.json: extract it from your client (`tools/extract/`); an
  extraction without it fails the Equal assertions.
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.Spell.Prerequisite

  # 5734 / 5735: PositionalRequirement 53 (angleCenter 180, angleRange 140), Equal / NotEqual.
  @inside 5734
  @outside 5735

  @target %{guid: 1, position: {0.0, 0.0, 0.0}, rotation: {0.0, 0.0, 0.0}}

  defp caster_at(position), do: %{guid: 2, position: position, rotation: {0.0, 0.0, 0.0}}

  describe "type 108" do
    test "the other unit inside the cone meets Equal, not NotEqual" do
      caster = caster_at({0.0, 0.0, 5.0})
      assert Prerequisite.met?(@inside, @target, caster)
      refute Prerequisite.met?(@outside, @target, caster)
    end

    test "the other unit outside the cone meets NotEqual, not Equal" do
      for position <- [{0.0, 0.0, -5.0}, {5.0, 0.0, 0.0}] do
        caster = caster_at(position)
        refute Prerequisite.met?(@inside, @target, caster)
        assert Prerequisite.met?(@outside, @target, caster)
      end
    end

    test "with no other unit, Equal fails and NotEqual holds" do
      refute Prerequisite.met?(@inside, @target)
      assert Prerequisite.met?(@outside, @target)
    end
  end

  describe "handled?/1" do
    test "every condition has a rule, through nested prerequisites" do
      assert Prerequisite.handled?(@inside)
      assert Prerequisite.handled?(7667)
      # 281: one condition of type 38, which has no rule.
      refute Prerequisite.handled?(281)
      # 710: OtherPrerequisite (11) of 708 and 709, whose conditions are type 38.
      refute Prerequisite.handled?(710)
      refute Prerequisite.handled?(0)
      refute Prerequisite.handled?(nil)
    end
  end

  describe "type 60" do
    # 7667: stacks < 2, 7668: stacks = 2, of Spell4 29994, counted for the other unit only.
    test "only the other unit's stacks count" do
      mine = %{aura_caster_stacks: %{{29_994, 2} => 2}}
      someone_elses = %{aura_caster_stacks: %{{29_994, 3} => 2}}
      caster = caster_at({0.0, 0.0, 0.0})

      assert Prerequisite.met?(7668, mine, caster)
      refute Prerequisite.met?(7667, mine, caster)
      refute Prerequisite.met?(7668, someone_elses, caster)
      assert Prerequisite.met?(7667, someone_elses, caster)
    end
  end
end
