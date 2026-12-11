defmodule BezgelorWorld.Scripts.ColdburrowPrisonersTest do
  @moduledoc """
  Coldburrow Cavern had two of the retail prisoners of "Indigenous Intelligence" (3668, objective
  4745): two Skeech cocoons (Imprisoned Survivor 14124) and no Exile (Captured Exile Survivor
  12487/12488). `BezgelorWorld.Scripts.ColdburrowPrisoners` puts an Exile at each of the eighteen
  Jabbithole spots and a cocoon at each spot without a captured one.
  """
  use ExUnit.Case, async: true

  @moduletag :no_client_data

  alias BezgelorWorld.Scripts.ColdburrowPrisoners, as: P

  test "eighteen spots, sixteen new cocoons (two are captured)" do
    assert length(P.spots()) == 18
    assert length(P.cocoon_spots()) == 16
    refute {4965.5, -705.5, -5666.5} in P.cocoon_spots()
    assert {4965.5, -705.5, -5666.5} in P.spots()
  end

  test "load spawns an Exile per spot, male and female in turn, and a cocoon per new spot" do
    {actions, _} = P.on_load(nil)
    spawns = for {:spawn, id, _pos, _opts} <- actions, do: id
    assert Enum.count(spawns, &(&1 in [12_487, 12_488])) == 18
    assert Enum.count(spawns, &(&1 == 12_487)) == 9
    assert Enum.count(spawns, &(&1 == 14_124)) == 16
    assert Enum.count(actions, &match?({:set_flags, _, %{passive: true}}, &1)) == 34
  end
end
