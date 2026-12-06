defmodule BezgelorWorld.TransportShipsTest do
  @moduledoc """
  Transport ships (`transport_ships.json`): Illium's Ship to Whitevale (Creature2 67494) is an
  InstancePortal unit of type 1 whose row names no map and whose activate spells are Activate
  only. Its click was refused with InstanceNotFound;
  it now leads to Palerock Post (WorldLocation2 32543).
  """
  use ExUnit.Case, async: true

  alias BezgelorWorld.{Instances, TransportShips}
  alias BezgelorWorld.Zone.PortalPads

  @ship 67_494

  test "the Illium ship to Whitevale arrives at Palerock Post" do
    assert %{creature: @ship, to: to} = TransportShips.get(@ship)
    assert to.world_id == 51
    assert to.zone_id == 1151
    assert {x, y, z} = to.position
    assert_in_delta x, 1779.948, 0.01
    assert_in_delta y, -998.343, 0.01
    assert_in_delta z, -734.381, 0.01
  end

  test "the ship is a clickable portal that travels to its destination" do
    assert PortalPads.clickable_portal?(@ship)
    refute PortalPads.walk_in?(@ship)

    assert {:ok, %{direction: :travel, creature_id: @ship, type: 1, to: %{world_id: 51}}} =
             Instances.portal(@ship)
  end

  test "a ship without an entry stays refused" do
    # Illium's Star-Comm Basin transport (Creature2 70678): the same kind of unit, no destination yet.
    assert TransportShips.get(70_678) == nil
    assert {:error, :unknown_destination} = Instances.portal(70_678)
  end

  test "every ship in the table is a clickable portal with a destination in a world that exists" do
    ships = TransportShips.all()
    assert map_size(ships) == 38

    for {creature_id, %{to: to}} <- ships do
      assert PortalPads.clickable_portal?(creature_id), "#{creature_id} is not a clickable portal"
      assert {:ok, %{direction: :travel}} = Instances.portal(creature_id)
      assert BezgelorProtocol.Teleport.valid_world?(to.world_id)
      assert BezgelorProtocol.Teleport.valid_position?(to.position)
    end
  end

  # Northern Wastes (world 1658), Crimson Badlands (world 2997) and Arcterra (world 3335) are reached
  # one way only: the ship has no return, and the player leaves by recall to a bind point.
  test "the ships to Northern Wastes, Crimson Badlands and Arcterra go one way, into their worlds" do
    for {ship, world} <- [{67_501, 1658}, {67_489, 1658}, {67_491, 2997}, {67_480, 2997}, {70_783, 3335}, {70_782, 3335}] do
      assert %{to: %{world_id: ^world}} = TransportShips.get(ship)
      assert {:ok, %{direction: :travel}} = Instances.portal(ship)
    end
  end

  # The default way back of each one-way ship (tools/transport_returns/generate.py, derived from the departure
  # unit's captured position): the return unit stands 3 m from the ship's arrival and takes the player 3 m from
  # the departure unit. {return unit, departure ship, the departure's world}.
  test "each generated return stands at its one-way arrival and leads 3 m from the departure unit" do
    returns = [
      {46_182, 67_490, 51},
      {46_183, 67_501, 22},
      {46_184, 67_489, 51},
      {46_185, 67_491, 22},
      {70_780, 67_480, 51},
      {70_781, 70_783, 22},
      {44_777, 70_782, 51}
    ]

    for {ret, ship, dep_world} <- returns do
      %{to: to} = TransportShips.get(ret)
      assert to.world_id == dep_world
      assert {:ok, %{direction: :travel}} = Instances.portal(ret)

      # The departure unit's captured spot; the return lands 3 m from it.
      dep = spawn_position(dep_world, ship)
      assert dep, "departure #{ship} has no captured spawn in world #{dep_world}"
      assert_in_delta distance(pos(to.position), dep), 3.0, 0.05

      # The return unit stands within 4 m of the ship's arrival, in the arrival's world.
      %{to: arrival} = TransportShips.get(ship)

      assert Enum.any?(
               BezgelorWorld.DesignedSpawns.for_world(arrival.world_id),
               &(&1.creature_id == ret and distance(pos(&1.position), pos(arrival.position)) <= 4.0)
             ),
             "no return unit #{ret} within 4 m of the arrival of #{ship}"
    end
  end

  # A ship entry is keyed by creature, so a return unit that stands anywhere else becomes a transport
  # there too (Creature2 13306 is the escape pod of quest 3770 in Tremor Ridge).
  test "a return unit is used for nothing else" do
    spawns = for {_world, list} <- BezgelorWorld.DesignedSpawns.all(), spawn <- list, do: spawn

    for ret <- return_ids() do
      uses = Enum.filter(spawns, &(&1.creature_id == ret))
      assert [%{label: "Default way back" <> _}] = uses, "return unit #{ret} stands elsewhere too"
    end
  end

  # Two ships can arrive on one spot (both factions' Arcterra ships do): their returns must stand apart,
  # or a click lands on either and can send the player to the other capital.
  test "no two return units stand on top of each other" do
    units =
      for {world, list} <- BezgelorWorld.DesignedSpawns.all(),
          spawn <- list,
          spawn.creature_id in return_ids(),
          String.starts_with?(spawn.label, "Default way back"),
          do: {world, spawn.creature_id, pos(spawn.position)}

    assert length(units) == 7

    for {w1, c1, p1} <- units, {w2, c2, p2} <- units, w1 == w2, c1 < c2 do
      assert distance(p1, p2) >= 2.0, "return units #{c1} and #{c2} stand #{distance(p1, p2)} m apart"
    end
  end

  # A return is for the faction that made the trip (test sheet A24): Illium's departures are Dominion (166),
  # Thayd's are Exile (167). The other faction's click does nothing.
  test "each return is limited to the faction of its departure capital" do
    for {ret, faction} <- [
          {46_182, 167},
          {46_183, 166},
          {46_184, 167},
          {46_185, 166},
          {70_780, 167},
          {70_781, 166},
          {44_777, 167}
        ] do
      assert %{faction: ^faction, to: %{world_id: world}} = TransportShips.get(ret)
      assert world == if(faction == 166, do: 22, else: 51)
      assert {:ok, %{direction: :travel, faction: ^faction} = portal} = Instances.portal(ret)

      other = if faction == 166, do: 167, else: 166
      assert TransportShips.allowed?(portal, faction)
      refute TransportShips.allowed?(portal, other)
      refute TransportShips.allowed?(portal, nil)
    end
  end

  test "a ship without a faction is for everyone, the one-way ships and the capitals' ships included" do
    for ship <- [67_490, 67_501, 67_494, 47_606] do
      entry = TransportShips.get(ship)
      refute Map.has_key?(entry, :faction)
      assert TransportShips.allowed?(entry, 166)
      assert TransportShips.allowed?(entry, 167)
    end
  end

  test "an entry's faction is read from the table" do
    table =
      TransportShips.parse(%{
        "ships" => [
          %{"creature" => 1, "faction" => 167, "to" => %{"world_id" => 51, "position" => [1, 2, 3]}},
          %{"creature" => 2, "to" => %{"world_id" => 51, "position" => [1, 2, 3]}}
        ]
      })

    assert %{faction: 167} = table[1]
    refute Map.has_key?(table[2], :faction)
  end

  defp return_ids, do: [46_182, 46_183, 46_184, 46_185, 70_780, 70_781, 44_777]

  defp spawn_position(world, creature) do
    {:ok, zone} = BezgelorData.Store.get_creature_spawns(world)

    Enum.find_value((zone[:creature_spawns] || []) ++ (zone[:object_spawns] || []), fn s ->
      if s.creature_id == creature, do: pos(s.position)
    end)
  end

  defp pos({x, y, z}), do: {x, y, z}
  defp pos([x, y, z]), do: {x * 1.0, y * 1.0, z * 1.0}

  defp distance({x1, y1, z1}, {x2, y2, z2}),
    do: :math.sqrt((x1 - x2) ** 2 + (y1 - y2) ** 2 + (z1 - z2) ** 2)

  test "Farside's ships are still held back: no landing was tested there" do
    # Farside (Illium's and Thayd's panels).
    for ship <- [67_492, 67_487] do
      assert TransportShips.get(ship) == nil
      assert {:error, :unknown_destination} = Instances.portal(ship)
    end
  end

  test "the return ships arrive in the capitals' spaceports" do
    for ship <- [47_606, 51_204, 70_404, 70_386, 70_388],
        do: assert(%{to: %{world_id: 22, zone_id: 2193}} = TransportShips.get(ship))

    for ship <- [47_605, 51_208, 70_405, 70_387, 70_389],
        do: assert(%{to: %{world_id: 51, zone_id: 2548}} = TransportShips.get(ship))
  end

  test "the Thayd ships land in the Exile places" do
    # Whitevale: Thermock Hold; Grimvault: The Final Stand.
    assert %{to: %{world_id: 51, zone_id: 1099}} = TransportShips.get(67_490)
    assert %{to: %{world_id: 1061, zone_id: 2526}} = TransportShips.get(67_488)
  end

  test "the Wilderrun ships land where each faction's Scientist portal arrives" do
    # Illium: Fort Vigilance (WorldLocation2 21660); Thayd: Fool's Hope (21659).
    assert %{to: %{world_id: 22, zone_id: 1404, position: {x, _, z}}} = TransportShips.get(47_505)
    assert_in_delta x, 1153.26, 0.01
    assert_in_delta z, -2001.445, 0.01

    assert %{to: %{world_id: 22, zone_id: 1403}} = TransportShips.get(47_459)
  end

  test "an entry with an explicit position, and one whose destination is unknown" do
    table =
      TransportShips.parse(%{
        "ships" => [
          %{
            "creature" => 1,
            "to" => %{"world_id" => 51, "zone_id" => 7, "position" => [1, 2, 3], "yaw" => 180}
          },
          %{"creature" => 2, "to" => nil},
          %{"creature" => 3, "to" => %{"world_location" => 0}}
        ]
      })

    assert %{
             1 => %{
               to: %{
                 world_id: 51,
                 zone_id: 7,
                 position: {x, y, z},
                 rotation: {yaw, _, _}
               }
             }
           } = table

    assert {x, y, z} == {1.0, 2.0, 3.0}
    assert_in_delta yaw, :math.pi(), 1.0e-6
    assert map_size(table) == 1
  end
end
