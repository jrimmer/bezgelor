defmodule BezgelorWorld.LiveEvents.WinterfestShopTillYouDropTest do
  @moduledoc """
  The Shop Till You Drop station of Protostar Winterfest's SuperMall (public event 679): "Gather as many
  heavy to light gifts as you can carry and put them in the drop-off chest when you can't carry anymore"
  (4601, 80 gifts banked), with "Shop till you drop as fast as you can" (4602, 250 s, beside it and done
  with it). The station opens with its gather objective (4603, "in front of the Shop 'Til You Drop
  store", marker creature 68604).

  First tests of the task: the station's units stand in the mall's instance, and its objective lines are
  in the 679 definition's maps, as the Deals station's are (`4476` with `4543`).
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.PublicEvent.Definitions

  @event 679
  @count 4601
  @timer 4602

  @instance Path.expand("../../../bezgelor_data/priv/data/instances/protostar-supermall.json", __DIR__)

  defp placed do
    @instance |> File.read!() |> Jason.decode!() |> Map.fetch!("spawns") |> MapSet.new(& &1["creature_id"])
  end

  for {label, id} <- [gather_marker: 68_604, speed_boost: 68_923, drop_off_chest: 68_855] do
    test "Shop Till You Drop: the #{label} (creature #{id}) is placed in the SuperMall's instance" do
      assert MapSet.member?(placed(), unquote(id)),
             "creature #{unquote(id)} (#{unquote(label)} of the Shop Till You Drop station) is placed nowhere " <>
               "in protostar-supermall.json; the station cannot be played without it"
    end
  end

  test "the data gives the station its timer beside its count" do
    d = Definitions.get(@event)

    assert @timer in Map.get(d.alongside, @count, [])
    assert @timer in Map.get(d.succeed_with, @count, [])
    assert @timer in d.may_fail
    assert @timer in d.not_required
  end
end
