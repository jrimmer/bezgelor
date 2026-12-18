defmodule BezgelorWorld.Crafting.ChallengeRewardBagsTest do
  @moduledoc """
  Reports 3142 and 2916 (issue #958): the crafter and runecrafting bags of the challenge reward tracks
  opened into the same fixed crafting materials, "iron chunks and a luminite crystal" — the generic
  materials roll of a type 212 container (`BezgelorWorld.Crafting.Salvage.roll/2`, ore of the bag's
  material tier) — instead of what the bag's own tooltip says it holds.

  The bags are found the way the client hands them out: every Item2 a Challenge reward track
  (`RewardTrack` type 3) offers as a row's choice, whose type is 212 (Salvageable Container) and whose
  tooltip names crafting resources or a rune. Each is opened the way the client opens it
  (ClientItemUseLootBag, `Salvage.use_item/2`) and must give what the client data names: a rune for a
  runecrafting bag, a crafting resource of the bag's tier for a crafter's bag, a rare one for a hoard.

  The Challenger's gear bags are the control: they still give one piece of gear for the class.
  """
  use BezgelorDb.DataCase

  alias BezgelorData.Store
  alias BezgelorProtocol.Packets.World.ServerItemDelete
  alias BezgelorWorld.Crafting.{LootBags, Salvage}
  alias BezgelorWorld.Rewards.TrackRules
  alias BezgelorWorld.{Inventory, SupplySatchel}

  # The client's crafting tiers: the power levels of the Runecrafting rune fragments and set focuses
  # (TradeskillMaterial category 18), and of the Runecrafting bags themselves.
  @tier_levels [10, 20, 30, 40, 50, 80, 100, 120]
  @rune_family 33
  @fusion_rune 358

  setup do
    {_account, character} = account_with_character(level: 50)
    %{c: %{id: character.id, name: character.name, level: 50}, cid: character.id}
  end

  defp give(cid, item_id, count \\ 1) do
    {:ok, model} = cid |> Inventory.load() |> Inventory.create(item_id, count, :admin)
    {:ok, _} = Inventory.commit(model)
  end

  defp held(cid, item_id),
    do: cid |> Inventory.load() |> Inventory.items() |> Enum.find(&(&1.item_id == item_id))

  defp item_count(cid, item_id), do: cid |> Inventory.load() |> Inventory.item_count(item_id)

  defp total(cid, item_id),
    do: item_count(cid, item_id) + SupplySatchel.count(SupplySatchel.load(cid), item_id)

  defp row(item_id) do
    {:ok, row} = Store.get(:items, item_id)
    row
  end

  defp name(item_id), do: BezgelorData.Names.text(row(item_id).name_text_id)
  defp tooltip(item_id), do: BezgelorData.Names.text(row(item_id).tooltip_text_id) || ""

  # Every Item2 a Challenge reward track offers as a choice.
  defp challenge_items do
    for track <- Map.values(TrackRules.tracks()),
        track.type == 3,
        row <- track.rows |> Map.values() |> List.flatten(),
        choice <- row.choices,
        choice.type == 0,
        into: MapSet.new(),
        do: choice.id
  end

  # The client's satchel materials (TradeskillMaterial.item2IdStatRevolution): the items a crafting
  # resource bag can hold.
  defp materials do
    for m <- Store.list(:tradeskill_materials),
        id = Map.get(m, :item2IdStatRevolution, 0),
        id > 0,
        into: MapSet.new(),
        do: id
  end

  # A 212 container whose tooltip names crafting resources or a rune: a crafter's bag, a runecrafting
  # bag, a rune cache or a hoard.
  defp bag?(item_id) do
    text = tooltip(item_id)
    row(item_id).type_id == 212 and (text =~ ~r/crafting resources/i or text =~ ~r/\brune\b/i)
  end

  defp stage(item_id) do
    text = tooltip(item_id)

    cond do
      text =~ ~r/runecrafting resources/i -> :rune
      text =~ ~r/fusion rune/i -> :fusion_rune
      text =~ ~r/\brune\b/i -> :rune
      text =~ ~r/rare crafting materials/i -> :rare
      text =~ ~r/crafting resources/i -> :resource
      true -> :other
    end
  end

  # The tier a bag is for: its power level, or the nearest tier level for the hoards whose power levels
  # (6, 22, 29, 42, 46) are the level bands of the challenge tracks that offer them.
  defp tier(bag), do: Enum.min_by(@tier_levels, &{abs(&1 - row(bag).power_level), &1})

  # The client's items the bag can hold, read here from the tables rather than from the rule: a rune is
  # an Item2 of the rune family at the tier (the client's live rune types, not the deprecated 531/535);
  # a crafting resource is a TradeskillMaterial item of the tier; a rare one is of quality 4 or better.
  defp named_pool(bag) do
    level = tier(bag)
    items = Store.list(:items)

    case stage(bag) do
      :rune ->
        for i <- items,
            i.family_id == @rune_family,
            i.power_level == level,
            i.type_id not in [531, 535],
            do: i.id

      :fusion_rune ->
        for i <- items,
            i.family_id == @rune_family,
            i.power_level == level,
            i.type_id == @fusion_rune,
            do: i.id

      :resource ->
        materials = materials()
        for i <- items, MapSet.member?(materials, i.id), i.power_level == level, do: i.id

      :rare ->
        materials = materials()

        for i <- items,
            MapSet.member?(materials, i.id),
            i.power_level == level,
            i.quality_id >= 4,
            do: i.id
    end
  end

  # Open the bag the way the client does: ClientItemUseLootBag with its location, index and guid.
  defp open(c, cid, bag) do
    %{location: location, index: index, id: guid} = held(cid, bag)
    Salvage.use_item(c, %{location: location, bag_index: index, item_guid: guid})
  end

  test "every crafter and runecrafting bag a challenge track hands out gives what its tooltip names",
       %{c: c, cid: cid} do
    bags = challenge_items() |> Enum.filter(&bag?/1) |> Enum.sort()

    # the families of the reports and of every challenge track: the crafter's bags, the runecrafting
    # bags and the rune caches, the hoards and the Gladiator's runecrafting bag
    for bag <- [84_758, 84_762, 83_755, 83_760, 84_698, 84_699, 85_146] do
      assert bag in bags, "challenge bag #{bag}"
      assert stage(bag) != :other, "challenge bag #{bag} names its contents"
    end

    for bag <- bags do
      pool = named_pool(bag)

      refute pool == [],
             "bag #{bag} (#{tooltip(bag)}) names a pool the client's tables do not hold"

      give(cid, bag)
      assert {:ok, packets, yield} = open(c, cid, bag), "bag #{bag} #{name(bag)}"

      assert Enum.any?(packets, &match?(%ServerItemDelete{reason: :salvage}, &1)),
             "bag #{bag} is used up"

      assert item_count(cid, bag) == 0, "bag #{bag} is used up"

      assert [{item, count} | rest] = yield
      assert rest == [], "bag #{bag} gives one kind of thing, not #{inspect(yield)}"
      assert count >= 1

      assert item in pool,
             "bag #{bag} #{name(bag)} gave #{item} #{name(item)}, not one of its #{length(pool)} named contents"

      assert total(cid, item) == count, "bag #{bag} gives its contents"
    end
  end

  test "a runecrafting bag gives a rune of its tier, never the ore of the generic roll", %{
    c: c,
    cid: cid
  } do
    for bag <- [83_755, 83_756, 83_757, 83_758, 83_759, 83_760] do
      level = tier(bag)
      give(cid, bag)
      assert {:ok, _packets, [{rune, 1}]} = open(c, cid, bag), "bag #{bag} #{name(bag)}"
      assert %{family_id: 33, power_level: ^level} = row(rune)
      assert BezgelorData.Runes.rune_elements(rune) != nil
      # the report's "iron chunks and a luminite crystal"
      refute rune in [81_821, 81_822, 81_823]
      assert SupplySatchel.load(cid) == %{}
    end
  end

  test "a crafter's bag gives a crafting resource of its tier from the whole tier, not ore alone",
       %{c: c, cid: cid} do
    for bag <- [84_758, 84_759, 84_760, 84_761, 84_762, 85_077, 85_081] do
      level = tier(bag)
      pool = named_pool(bag)

      refute Enum.all?(pool, &(row(&1).family_id == 27 and row(&1).type_id in [197, 270, 271])),
             "bag #{bag} names only ore"

      give(cid, bag)
      assert {:ok, _packets, [{item, count}]} = open(c, cid, bag), "bag #{bag} #{name(bag)}"
      assert %{power_level: ^level} = row(item)
      assert item in pool
      assert count >= 1
    end
  end

  test "a hoard gives a rare crafting resource of its tier", %{c: c, cid: cid} do
    for bag <- [84_698, 84_722, 84_726, 84_734, 84_738] do
      give(cid, bag)
      assert {:ok, _packets, [{item, count}]} = open(c, cid, bag), "bag #{bag} #{name(bag)}"
      assert %{quality_id: quality} = row(item)
      assert quality >= 4, "hoard #{bag} gave #{item} #{name(item)} of quality #{quality}"
      assert item in named_pool(bag)
      assert count >= 1
    end
  end

  test "a rune cache gives a rune of its tier, a fusion rune when its tooltip names one", %{
    c: c,
    cid: cid
  } do
    for bag <- [84_699, 84_723, 84_727, 84_735, 84_739] do
      level = tier(bag)
      give(cid, bag)
      assert {:ok, _packets, [{rune, 1}]} = open(c, cid, bag), "bag #{bag} #{name(bag)}"
      assert %{family_id: 33, power_level: ^level} = row(rune)

      if tooltip(bag) =~ ~r/fusion rune/i,
        do: assert(row(rune).type_id == @fusion_rune, "cache #{bag} gives a fusion rune"),
        else: assert(BezgelorData.Runes.rune_elements(rune) != nil)
    end
  end

  test "the same bag gives different contents across openings, not one fixed pair", %{
    c: c,
    cid: cid
  } do
    bag = 84_758

    picks =
      for _ <- 1..12 do
        give(cid, bag)
        {:ok, _, [{item, _}]} = open(c, cid, bag)
        item
      end

    assert length(Enum.uniq(picks)) > 1, "the bag always gave #{inspect(Enum.uniq(picks))}"
  end

  test "the control: a Challenger's gear bag still gives one piece of gear for the class", %{
    c: c,
    cid: cid
  } do
    for bag <- [85_152, 85_163, 85_237] do
      give(cid, bag)
      assert {:ok, _packets, [{gear, 1}]} = open(c, cid, bag), "bag #{bag}"
      assert %{type_id: type} = row(gear)
      refute LootBags.container_type?(type)

      assert BezgelorWorld.DayOne.ScenarioKit.slots(1)
             |> Enum.any?(fn {slot_type, _} -> slot_type == type end)

      assert SupplySatchel.load(cid) == %{}
    end
  end
end
