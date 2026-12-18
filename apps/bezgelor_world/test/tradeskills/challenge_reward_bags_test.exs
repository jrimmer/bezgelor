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

  # The client's crafting tiers: the power levels of its Runecrafting materials (rune fragments and set
  # focuses, TradeskillMaterial category 18), which are the Runecrafting bags' own levels.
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

  # The client's satchel materials (TradeskillMaterial.item2IdStatRevolution), by the category the
  # tradeskill that gathers or makes them uses: what a "crafting resources" bag can hold.
  defp materials do
    for m <- Store.list(:tradeskill_materials),
        id = Map.get(m, :item2IdStatRevolution, 0),
        id > 0,
        into: Map.new(),
        do: {id, Map.get(m, :tradeskillMaterialCategoryId)}
  end

  # The TradeskillMaterialCategory named like the tradeskill (its own name, "Runecrafting").
  defp category(tradeskill_id) do
    name =
      case BezgelorData.Tradeskills.tradeskill(tradeskill_id) do
        %{localizedTextIdName: text_id} -> BezgelorData.Names.text(text_id)
        _ -> nil
      end

    for c <- Store.list(:tradeskill_material_categories),
        BezgelorData.Names.text(Map.get(c, :localizedTextIdName)) == name,
        do: c.id
  end

  # A 212 container whose tooltip names crafting resources, a rune or rare crafting materials: a
  # crafter's bag, a runecrafting bag, a rune cache or a hoard.
  defp bag?(item_id) do
    text = tooltip(item_id)

    row(item_id).type_id == 212 and
      (text =~ ~r/crafting resources/i or text =~ ~r/\brune\b/i or
         text =~ ~r/rare crafting materials/i)
  end

  # What the bag's own tooltip says it holds: :runecrafting for "random Lesser Runecrafting resources",
  # :crafting for "random Expert crafting resources", :rune for "Contains a Greater Fusion Rune" and
  # :rare for "Contains a small amount of rare crafting materials".
  defp stage(item_id) do
    text = tooltip(item_id)

    cond do
      text =~ ~r/runecrafting resources/i -> :runecrafting
      text =~ ~r/crafting resources/i -> :crafting
      text =~ ~r/\brune\b/i -> :rune
      text =~ ~r/rare crafting materials/i -> :rare
      true -> :other
    end
  end

  # The tier a bag is for: its own power level when the client has that tier, else the nearest one (the
  # hoards sit between tiers: 6, 22, 29, 42, 46).
  defp tier(bag), do: Enum.min_by(@tier_levels, &{abs(&1 - row(bag).power_level), &1})

  # The client's items the bag's tooltip names for its tier, read here from the tables rather than from
  # the rule the server uses: a "resources" bag holds the tier's TradeskillMaterial items (of every
  # category for a crafter's bag, of the Runecrafting category for a runecrafting bag); a rune cache a
  # rune of the tier (a fusion rune when it names one); a hoard a rare material (quality 4 or better).
  defp named_pool(bag) do
    level = tier(bag)
    items = Store.list(:items)
    materials = materials()

    case stage(bag) do
      :crafting ->
        for i <- items, Map.has_key?(materials, i.id), i.power_level == level, do: i.id

      :runecrafting ->
        categories = category(22)
        for i <- items, Map.get(materials, i.id) in categories, i.power_level == level, do: i.id

      :rune ->
        for i <- items,
            i.family_id == @rune_family,
            i.power_level == level,
            i.type_id not in [531, 535],
            do: i.id

      :rare ->
        for i <- items,
            Map.has_key?(materials, i.id),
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

    # the families of the reports and of the challenge tracks: the crafter's bags (Novice to Expert),
    # the runecrafting bags (Lesser to Superb), the rune caches and the hoards
    for bag <- [84_758, 84_762, 83_755, 83_760, 84_698, 84_699, 84_722, 84_739] do
      assert bag in bags, "challenge bag #{bag}"
      assert stage(bag) != :other, "challenge bag #{bag} names its contents"
    end

    for bag <- bags do
      pool = named_pool(bag)

      refute pool == [],
             "bag #{bag} (#{tooltip(bag)}) names a pool the client's tables do not hold"

      before = total(cid, bag)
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

      assert total(cid, bag) == before, "bag #{bag} is gone"
    end
  end

  test "a runecrafting bag gives a Runecrafting resource of its tier, never the ore of the generic roll",
       %{c: c, cid: cid} do
    runecrafting = category(22)

    for bag <- [83_755, 83_756, 83_757, 83_758, 83_759, 83_760] do
      level = tier(bag)
      give(cid, bag)
      assert {:ok, _packets, [{item, count}]} = open(c, cid, bag), "bag #{bag} #{name(bag)}"
      assert %{power_level: ^level} = row(item)
      # a Runecrafting material: a rune fragment, a set focus or a sign the trade makes
      assert Map.get(materials(), item) in runecrafting, "bag #{bag} gave #{item} #{name(item)}"
      assert count >= 1
      # the report's "iron chunks and a luminite crystal"
      refute item in [81_821, 81_822, 81_823], "bag #{bag} gave ore"
    end
  end

  test "a crafter's bag gives a crafting resource of its tier from the whole tier, not ore alone",
       %{c: c, cid: cid} do
    for bag <- [84_758, 84_759, 84_760, 84_761, 84_762] do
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
