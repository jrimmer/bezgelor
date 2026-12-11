defmodule BezgelorWorld.Scripts.ColdburrowPrisonersTest do
  @moduledoc """
  Coldburrow Cavern had two of the retail prisoners of "Indigenous Intelligence" (3668, objective
  4745): two Skeech cocoons (Imprisoned Survivor 14124) and no Exile (Captured Exile Survivor
  12487/12488). In retail five Exiles sat free (three by the Xenobreeder, two at the fire) and every
  other prisoner hung in a cocoon: `BezgelorWorld.Scripts.ColdburrowPrisoners` places them so.
  """
  use ExUnit.Case, async: true

  @moduletag :no_client_data

  alias BezgelorWorld.Scripts.ColdburrowPrisoners, as: P

  test "eighteen spots: five free Exiles, eleven new cocoons, two captured cocoons" do
    assert length(P.spots()) == 18
    assert length(P.free_spots()) == 5
    assert Enum.all?(P.free_spots(), &(&1 in P.spots()))
    assert length(P.cocoon_spots()) == 11
    assert MapSet.disjoint?(MapSet.new(P.free_spots()), MapSet.new(P.cocoon_spots()))
    refute {4965.5, -705.5, -5666.5} in P.cocoon_spots()
  end

  test "load spawns five Exiles and eleven cocoons, none on another" do
    {actions, _} = P.on_load(nil)
    spawns = for {:spawn, id, pos, _opts} <- actions, do: {id, pos}
    assert Enum.count(spawns, fn {id, _} -> id in [12_487, 12_488] end) == 5
    assert Enum.count(spawns, fn {id, _} -> id == 14_124 end) == 11
    assert length(Enum.uniq_by(spawns, &elem(&1, 1))) == 16
    assert Enum.count(actions, &match?({:set_flags, _, %{passive: true}}, &1)) == 16
  end
end
