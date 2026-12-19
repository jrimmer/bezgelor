defmodule BezgelorWorld.LiveEvents.WinterfestLastOneInStockTest do
  @moduledoc """
  "Last One in Stock" (public event 679, world 3094): one player carries the last
  Giggle-Me-Gaffo plushie from the showroom, frenzied shoppers chase the carrier, and the
  station is won when its 260 s countdown ends with the plushie still in a player's hands.

  The station's objectives are the client's rows:

    * 4618 (ParticipantsInTriggerVolume) - gather in front of the showroom;
    * 5121 (TimedWin, 15 s, optional) - prepare yourself;
    * 4481 (TimedWin, 260 s) - protect the last one in stock;
    * 4645 (Script, 1, optional) - keep possession of the Giggle-Me-Gaffo;
    * 5122 (Script, 5, optional) - drive off other shoppers.

  `BezgelorWorld.Scripts.Winterfest.LastOneInStock` runs the station: it spawns the show's
  shoppers, hands the plushie to the first player at the display (a carry aura), sends a
  shopper after the carrier, and fails 4481 when a shopper takes the plushie.
  """
  use BezgelorWorld.ScriptCase, async: false

  import BezgelorWorld.ShiphandHelpers, only: [move: 3]

  alias BezgelorData.Instances
  alias BezgelorWorld.PublicEvent.Definitions
  alias BezgelorWorld.Zone.Instance

  @mall 3094
  @event 679
  # The station's own objectives.
  @gather 4618
  @prepare 5121
  @protect 4481
  @possession 4645
  @drive_off 5122
  # The showroom display the plushie stands on, and the unit that carries it.
  @showroom {434.299, -882.125, 390.853}
  @plushie 68_308
  @shoppers [68_868, 68_869]

  defp zone do
    start_zone(
      world_id: @mall,
      instance_id: 4_302,
      scripts: [{:map, [@mall], BezgelorWorld.Scripts.ProtostarWinterfestMapScript, nil}],
      instance: %{kind: :expedition, difficulty: 0, defeated: []}
    )
  end

  defp wl(id) do
    {:ok, w} = BezgelorData.get_world_location(id)
    {w.position0 / 1, w.position1 / 1, w.position2 / 1}
  end

  defp running(zone) do
    zone |> activity(:public_events) |> Map.get(:running) |> Enum.find(&(&1.id == @event))
  end

  defp objective(zone, id) do
    case running(zone) do
      nil -> nil
      e -> Enum.find(e.objective_states, &(&1.id == id))
    end
  end

  # Put the run at the station without walking the other fifteen steps: start it, gather at the
  # greeter, then open the station's gather step and complete it as the group arriving would.
  defp at_station(zone, conn) do
    player = enter(zone, conn, position: wl(47_085), character: [level: 20])
    assert eventually(fn -> match?(%{status: :active}, objective(zone, @gather)) end, 10_000)
    move(zone, player, @showroom)
    _ = Instance.info(zone)
    assert eventually(fn -> match?(%{status: :active}, objective(zone, @protect)) end, 10_000)
    player
  end

  test "every unit the station relies on stands in the mall" do
    placed = Instances.spawns(Instances.for_world(@mall), :normal) |> MapSet.new(& &1.creature_id)

    for id <- [@plushie | @shoppers], do: assert(id in placed, "creature #{id}")
  end

  test "the station's objectives are the client's, and its rule is written down" do
    definition = Definitions.get(@event)
    assert @protect in List.flatten(definition.sequence)
    assert @possession in Map.get(definition.alongside, @protect, [])
    assert @drive_off in Map.get(definition.alongside, @protect, [])
    refute @protect in Map.get(definition.not_required, [])
    assert Map.get(definition.credit, @protect, %{})[:carry] == [@plushie]
  end
end
