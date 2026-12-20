defmodule BezgelorWorld.Quest.BattleSuitTest do
  @moduledoc """
  "Suits Me Just Fine" (6161, Farside), GitHub #2778, report 3340: "no abilities appear and the player is removed
  from the suit". The Exile Battle Suit (Creature2 28319, a Vehicle with one pilot seat, UnitVehicle 383) seated its
  pilot for the 5 s every world vehicle does, with no bar. Its pilot now drives a copy of it, as the rocket bike's
  does, with its three attacks (ActionBarShortcutSet 266) until the quest is done.

  Objectives: 9472 "Pilot the Exile Battle Suit", 9474 the Darktide (TargetGroup 3155), 9753 Checkpoint Bravo.
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Quest.MemoryStore
  alias BezgelorWorld.Zone.Mounts

  @quest 6161
  @suit 28_319
  @dominion_suit 29_427
  @darktide [45_273, 45_274, 45_275, 61_846]
  # The suit stands at WorldLocation2 21177.
  @spot {3125.214, -679.225, -5382.275}

  setup do
    id = 78_300 + System.unique_integer([:positive])
    MemoryStore.reset(id)
    on_exit(fn -> MemoryStore.reset(id) end)
    zone = start_zone(world_id: 1421, instance_id: 878_300 + System.unique_integer([:positive]))
    {:ok, id: id, zone: zone}
  end

  defp quest(id, objectives, state \\ 1),
    do:
      MemoryStore.save_quest(id, %{
        id: @quest,
        state: state,
        flags: 2,
        objectives: objectives,
        reset: nil
      })

  defp progress(id),
    do: (id |> MemoryStore.dump() |> get_in([:quests, @quest]) || %{})[:objectives]

  defp player_info({world_id, instance_id}, guid),
    do:
      GenServer.call(Instance.via_tuple(world_id, instance_id), :get_state).player_info[guid] ||
        %{}

  defp suit_of(zone, guid), do: player_info(zone, guid)[:mount]

  defp enter_by_suit(zone, id) do
    [%{entity: %{guid: suit, position: {x, y, z}}}] = creatures_of(zone, @suit, @spot, 10.0)

    guid =
      enter(zone, connection(),
        id: id,
        position: {x + 2.0, y, z},
        character: [level: 34, faction_id: 167],
        health: 100_000
      )

    collect_packets(200)
    {guid, suit}
  end

  defp board(zone, id) do
    {guid, suit} = enter_by_suit(zone, id)
    Instance.board_vehicle(zone, guid, suit, 3, 0)
    assert eventually(fn -> suit_of(zone, guid) != nil end, 3_000)
    {guid, suit}
  end

  test "the pilot drives a copy of the suit, sees its bar, and is not put out after the ride time",
       %{id: id, zone: zone} do
    Application.put_env(:bezgelor_world, :world_vehicle_ride_ms, 300)
    on_exit(fn -> Application.delete_env(:bezgelor_world, :world_vehicle_ride_ms) end)
    quest(id, [0, 0, 0])
    {guid, suit} = board(zone, id)

    kinds = Enum.map(collect_packets(1_000), &elem(&1, 0))
    assert :server_show_action_bar in kinds

    ride = suit_of(zone, guid)
    assert ride.creature_id == @suit and ride.vehicle_id == 383
    assert ride.display_info == 26_520
    assert Mounts.shown_bar(ride, 0) == 266
    assert progress(id) == [1, 0, 0]

    # The unit stays, for this player too: they may leave the suit and want it back.
    assert Instance.get_creature(zone, suit)
    refute MapSet.member?(player_info(zone, guid)[:hidden_units] || MapSet.new(), suit)
    Instance.dismount(zone, guid)
    assert eventually(fn -> suit_of(zone, guid) == nil end, 3_000)
    Instance.board_vehicle(zone, guid, suit, 3, 0)
    assert eventually(fn -> suit_of(zone, guid) != nil end, 3_000)
  end

  test "a press of the suit's bar casts its attack, and neither the cast nor a hit puts the pilot out",
       %{id: id, zone: zone} do
    quest(id, [0, 0, 0])
    {guid, _suit} = board(zone, id)

    assert for(i <- 0..2, do: BezgelorData.Store.action_bar_shortcut(266, i)) ==
             [{7, 33_904}, {7, 33_905}, {7, 44_023}]

    press = %{set: 0, index: 0, target: 0, position: nil, client_cast_id: 5}
    assert Instance.bar_button(zone, guid, press) == :cast
    Process.sleep(300)
    assert suit_of(zone, guid)
    refute Mounts.cast_dismounts?(suit_of(zone, guid))
    refute Mounts.damage_dismounts?(suit_of(zone, guid))
  end

  test "the suit is left when the quest is achieved", %{id: id, zone: zone} do
    quest(id, [0, 12, 1])
    {guid, suit} = enter_by_suit(zone, id)
    # Boarding is the last open step here: the quest is achieved at once, and the suit is left.
    Instance.board_vehicle(zone, guid, suit, 3, 0)
    assert eventually(fn -> progress(id) == [1, 12, 1] end, 3_000)
    assert eventually(fn -> suit_of(zone, guid) == nil end, 3_000)
  end

  test "a player without the quest cannot board it", %{id: id, zone: zone} do
    {guid, suit} = enter_by_suit(zone, id)
    Instance.board_vehicle(zone, guid, suit, 3, 0)
    _ = Instance.info(zone)
    Process.sleep(300)
    assert suit_of(zone, guid) == nil
  end

  test "boarding counts for piloting only; the Darktide stand at the markers of the kill step",
       %{id: id, zone: zone} do
    quest(id, [0, 0, 0])
    _ = board(zone, id)
    assert progress(id) == [1, 0, 0]

    darktide = Enum.flat_map(@darktide, &creatures_of(zone, &1, {3060.0, -682.0, -5500.0}, 400.0))
    assert length(darktide) >= 12

    # One suit of each faction, not eleven more round the kill markers.
    for suit <- [@suit, @dominion_suit],
        do: assert(length(creatures_of(zone, suit, @spot, 1_000.0)) <= 2)
  end

  test "only the suits are driven as a copy" do
    assert Mounts.own_copy?(@suit) and Mounts.own_copy?(@dominion_suit)
    # A Taxi with a bar (the blimp) flies its route; the Corpse Rider has no bar.
    refute Mounts.own_copy?(26_359)
    refute Mounts.own_copy?(24_340)
    # Ordinary mounts ask for no quest.
    assert Mounts.ride_allowed?(34_552, nil)
    assert Mounts.ride_allowed?(22_404, nil)
  end
end
