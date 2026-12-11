defmodule BezgelorWorld.Scripts.ColdburrowPrisonersTest do
  @moduledoc """
  Coldburrow Cavern had two of the retail prisoners of "Indigenous Intelligence" (3668, objective
  4745): two Skeech cocoons (Imprisoned Survivor 14124) and no Exile (Captured Exile Survivor
  12487/12488). `BezgelorWorld.Scripts.ColdburrowPrisoners` puts an Exile at each Jabbithole spot that
  has no captured cocoon, and no cocoon over any Exile.
  """
  use ExUnit.Case, async: true

  @moduletag :no_client_data

  alias BezgelorWorld.Scripts.ColdburrowPrisoners, as: P

  test "eighteen spots, sixteen Exiles (two spots are the captured cocoons')" do
    assert length(P.spots()) == 18
    assert length(P.exile_spots()) == 16
    refute {4965.5, -705.5, -5666.5} in P.exile_spots()
    refute {4971.5, -706.5, -5739.5} in P.exile_spots()
  end

  test "load spawns only Exiles, male and female in turn, and no cocoon" do
    {actions, _} = P.on_load(nil)
    spawns = for {:spawn, id, _pos, _opts} <- actions, do: id
    assert length(spawns) == 16
    assert Enum.count(spawns, &(&1 == 12_487)) == 8
    assert Enum.count(spawns, &(&1 == 12_488)) == 8
    refute 14_124 in spawns
    assert Enum.count(actions, &match?({:set_flags, _, %{passive: true}}, &1)) == 16
  end
end
