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

  `BezgelorWorld.Scripts.Winterfest.LastOneInStock` runs the station (`carry`, 260 s, the win when
  the plushie is still held at the end, and failure when a shopper takes it). This round ships the
  reduced station: the carry, the client's own 260 s goal and its win, with the shoppers as plain
  hostile units placed in the station's area; the shoppers' chase and their taking the plushie back
  are the next slice.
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

    assert Enum.find_index(List.flatten(definition.sequence), &(&1 == @gather)) <
             Enum.find_index(List.flatten(definition.sequence), &(&1 == @protect))

    assert @possession in Map.get(definition.alongside, @protect, [])
    assert @drive_off in Map.get(definition.alongside, @protect, [])
    assert @prepare in Map.get(definition.alongside, @protect, [])
    refute @protect in definition.not_required
    assert Map.get(definition.credit, @protect, %{})[:carry] == [@plushie]

    # The optional goals are credited for display and change no reward: the station's reward is the
    # gating objective 4481 with 4645.
    assert @possession in Map.get(definition.succeed_with, @protect, [])
    assert Map.get(definition.credit, @drive_off, %{})[:kill] == @shoppers
  end

  test "the shoppers stand in the station's own area, at the showroom the gather completes at" do
    {:ok, area} = BezgelorData.get_world_location(51_216)
    centre = {area.position0 / 1, area.position1 / 1, area.position2 / 1}
    assert area.radius >= 30.0

    shoppers =
      for spawn <- Instances.spawns(Instances.for_world(@mall), :normal),
          spawn.creature_id in @shoppers,
          do: spawn

    assert length(shoppers) == length(@shoppers)

    for spawn <- shoppers do
      {x, y, z} =
        case spawn.position do
          {a, b, c} -> {a, b, c}
          [a, b, c] -> {a, b, c}
        end

      assert :math.sqrt(
               :math.pow(x - elem(centre, 0), 2) + :math.pow(y - elem(centre, 1), 2) +
                 :math.pow(z - elem(centre, 2), 2)
             ) <= area.radius,
             "creature #{spawn.creature_id} stands outside the station's area"
    end

    # (the gather step completes at the showroom display itself)
    assert Map.get(Definitions.get(@event).centers, @gather) != nil
    assert Map.get(Definitions.get(@event).locations, @gather) == 51_216
  end

  test "the station is written down: the values its script uses are chosen ones" do
    script = BezgelorWorld.Scripts.Winterfest.LastOneInStock
    assert script.carry_spell() == 83_400
    assert script.plushie() == @plushie
    assert script.shoppers() == @shoppers
    assert script.take_range() > 0 and script.steal_range() > 0

    # Every unit it relies on is placed by the mall, so the station can be played.
    placed = MapSet.new(Instances.spawns(Instances.for_world(@mall), :normal), & &1.creature_id)
    for id <- [script.plushie() | script.shoppers()], do: assert(id in placed, "creature #{id}")
  end
end
