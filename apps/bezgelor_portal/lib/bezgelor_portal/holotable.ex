defmodule BezgelorPortal.Holotable do
  @moduledoc """
  What the Holotable pages show (`docs/design/holotable.md`): the instances, an
  instance's map levels, and what the server places on them. Read from the
  static data (`BezgelorData.Instances`, `BezgelorData.InstanceMaps`); nothing
  is stored.

  Every spawn, door and objective position is placed on one level: the one
  `InstanceMaps.level_of/2` gives, else the top-level map, marked
  `unknown_level`.
  """

  alias BezgelorData.{InstanceMaps, Instances, Names, Store}
  alias BezgelorWorld.Why.Hidden

  @kinds [:dungeon, :raid, :adventure, :expedition]

  @typedoc "Something the server places, ready to draw: `u` and `v` are 0 to 1 across its level's image."
  @type item :: %{
          key: String.t(),
          kind: :spawn | :door | :objective,
          name: String.t(),
          level_id: non_neg_integer() | nil,
          unknown_level: boolean(),
          u: float() | nil,
          v: float() | nil,
          position: [number()],
          provenance: String.t() | nil,
          basis: String.t() | nil,
          role: String.t() | nil,
          creature_ids: [{String.t(), non_neg_integer()}],
          facts: [{String.t(), String.t()}]
        }

  @doc "The instances with a map page, dungeons first, each kind by name."
  @spec instances() :: [map()]
  def instances do
    for i <- Instances.all(), Instances.kind(i) in @kinds do
      %{
        slug: i["slug"],
        name: i["name"],
        kind: Instances.kind(i),
        levels: length(InstanceMaps.levels(i["world_id"])),
        spawns: length(i["spawns"] || [])
      }
    end
    |> Enum.sort_by(&{Enum.find_index(@kinds, fn kind -> kind == &1.kind end), &1.name})
  end

  @doc "The instance as the server holds it now, if it has a map page."
  @spec instance(String.t()) :: map() | nil
  def instance(slug) do
    instance = Instances.get(slug)
    if Instances.kind(instance) in @kinds, do: instance
  end

  @doc "One instance's page: its levels, what is placed on them and its objectives."
  @spec page(String.t()) :: {:ok, map()} | :error
  def page(slug) do
    case instance(slug) do
      nil -> :error
      instance -> {:ok, page_of(instance, %{})}
    end
  end

  @doc """
  The page of `base` with a draft applied: what the draft adds or changes is
  marked `:draft` (on the level its change was made on), what it removes is kept
  as `:removed`, and a placement still without a height is drawn and marked.
  """
  @spec preview(map(), map()) :: map()
  def preview(base, draft) do
    # A missing height is filled for drawing only; the draft keeps it missing.
    unplaced =
      for change <- draft["changes"],
          match?([_, nil, _], change["set"]["position"]),
          into: MapSet.new(),
          do: change

    drawable =
      Map.update!(draft, "changes", fn changes ->
        Enum.map(changes, fn
          %{"set" => %{"position" => [x, nil, z]}} = change ->
            put_in(change, ["set", "position"], [x, 0, z])

          change ->
            change
        end)
      end)

    {shown, _skipped} = BezgelorData.Holotable.apply_document(base, drawable, "draft")

    marks =
      for change <- draft["changes"], change["op"] != "note", into: %{} do
        key = change_key(change)

        state =
          if change["op"] == "remove",
            do: :removed,
            else: if(change["op"] == "confirm", do: :confirmed, else: :draft)

        {key, %{state: state, level_id: change["map_zone_id"], needs_height: change in unplaced}}
      end

    removed =
      for %{"op" => "remove", "kind" => kind} = change <- draft["changes"],
          entry = removed_entry(base, kind, change),
          entry != nil,
          do: if(kind == "spawn", do: spawn_item(entry), else: door_item(entry))

    page = page_of(shown, marks)

    gone =
      Enum.map(removed, fn item ->
        item = Map.merge(item, %{state: :removed, needs_height: false})
        place(item, page.world_id, page.levels)
      end)

    %{page | items: page.items ++ gone}
  end

  @doc "The key of the item a change is about."
  def change_key(%{"kind" => "spawn", "id" => id}), do: "spawn:#{id}"

  def change_key(%{"kind" => "door"} = change) do
    door = Map.merge(change["was"] || %{}, change["set"] || %{})
    # A removed door is named by where it was.
    door = if change["op"] == "remove", do: change["was"], else: door
    door_key(door)
  end

  def change_key(_), do: nil

  # Flat, so a door keeps its key when its height is filled in.
  defp door_key(%{"creature_id" => id, "position" => [x, _, z]}),
    do: "door:#{:erlang.phash2({id, x / 1, z / 1})}"

  defp door_key(door), do: "door:#{:erlang.phash2(door)}"

  defp removed_entry(base, "spawn", change),
    do: Enum.find(base["spawns"] || [], &(&1["id"] == change["id"]))

  defp removed_entry(base, "door", %{"was" => was}),
    do: Enum.find(base["doors"] || [], &(door_key(&1) == door_key(was)))

  defp page_of(instance, marks) do
    world_id = instance["world_id"]
    levels = Enum.map(InstanceMaps.levels(world_id), &level/1)
    objectives = Enum.map(instance["objectives"] || [], &objective/1)

    items =
      Enum.map(instance["spawns"] || [], &spawn_item/1) ++
        Enum.map(instance["doors"] || [], &door_item/1) ++
        Enum.flat_map(objectives, &objective_item/1)

    items =
      Enum.map(items, fn item ->
        mark = Map.get(marks, item.key, %{state: nil, level_id: nil, needs_height: false})
        item = Map.merge(item, %{state: mark.state, needs_height: mark.needs_height})
        place(item, world_id, levels, mark.level_id)
      end)

    %{
      slug: instance["slug"],
      name: instance["name"],
      kind: Instances.kind(instance),
      world_id: world_id,
      levels: levels,
      items: items,
      objectives: objectives,
      encounters: for(e <- instance["encounters"] || [], id = e["id"], do: id)
    }
  end

  defp level(level) do
    %{
      id: level.id,
      folder: level.folder,
      name: Names.text(level.name_text_id) || spaced(level.folder),
      image?: match?({:ok, _}, InstanceMaps.image_path(level.folder)),
      map: level
    }
  end

  # "SkullcanoMoltenCavern" -> "Skullcano Molten Cavern", for a level without client text.
  defp spaced(folder), do: String.replace(folder, ~r/(?<=[a-z])(?=[A-Z0-9])/, " ")

  # `chosen`: the level a draft change was made on, which settles it.
  defp place(item, world_id, levels, chosen \\ nil) do
    {x, y, z} = List.to_tuple(item.position)

    {level, unknown} =
      case Enum.find(levels, &(&1.id == chosen)) do
        nil ->
          case InstanceMaps.level_of(world_id, {x, y, z}) do
            {:ok, id} -> {Enum.find(levels, &(&1.id == id)), false}
            :unknown -> {List.first(levels), true}
          end

        level ->
          {level, false}
      end

    case level do
      nil ->
        Map.merge(item, %{level_id: nil, unknown_level: true, u: nil, v: nil})

      level ->
        {u, v} = InstanceMaps.to_image(level.map, {x, z})
        Map.merge(item, %{level_id: level.id, unknown_level: unknown, u: u, v: v})
    end
  end

  defp spawn_item(spawn) do
    ids = creature_ids(spawn["creature_id"])

    %{
      key: "spawn:#{spawn["id"]}",
      kind: :spawn,
      entry: spawn,
      name: spawn["name"] || creature_name(ids),
      position: spawn["position"],
      provenance: spawn["provenance"],
      basis: spawn["basis"],
      role: spawn["role"],
      creature_ids: ids,
      facts:
        facts([
          {"Id", spawn["id"]},
          {"Facing", spawn["yaw"] && "#{spawn["yaw"]}°"},
          {"Encounter", spawn["encounter"]},
          {"Pack", spawn["pack"]},
          {"Phase", spawn["phase"]}
        ])
    }
  end

  defp door_item(door) do
    ids = creature_ids(door["creature_id"])

    %{
      key: door_key(door),
      kind: :door,
      entry: door,
      name: door["name"] || creature_name(ids),
      position: door["position"],
      provenance: door["provenance"],
      basis: door["basis"],
      role: nil,
      creature_ids: ids,
      facts: facts([{"Opens on objective", door["opens_on_objective"]}])
    }
  end

  defp objective(objective) do
    id = objective["objective_id"]

    %{
      key: "objective:#{id}",
      id: id,
      event_id: objective["event_id"],
      text: shown_text(objective["text"]) || shown_text(objective_text(id)) || "Objective #{id}",
      count: objective["count"],
      position: objective["position"],
      provenance: objective["provenance"],
      basis: objective["basis"],
      creature_ids: Enum.map(objective["creature_ids"] || [], &{"Creature", &1})
    }
  end

  defp objective_text(id) do
    case Store.get(:public_event_objectives, id) do
      {:ok, row} -> Names.text(Map.get(row, :localizedTextId))
      :error -> nil
    end
  end

  # Client text names things by markup (`$(creature=26072)`). `Why.Hidden.plain/1` names the
  # creatures; a spell or item keeps its id, which says more here than a gap would.
  # nil for a text with nothing to show: some objectives' client text is empty.
  defp shown_text(nil), do: nil

  defp shown_text(text) do
    case plain(text) do
      "" -> nil
      shown -> shown
    end
  end

  defp plain(text) do
    ~r/\$\w?\(\s*(creature|spell|vitem)\s*=\s*(\d+)\s*\)/
    |> Regex.replace(text, fn
      _, "creature", id -> "$(creature=#{id})"
      _, "vitem", id -> "item #{id}"
      _, kind, id -> "#{kind} #{id}"
    end)
    |> Hidden.plain()
  end

  defp objective_item(%{position: [_, _, _]} = objective) do
    [
      %{
        key: objective.key,
        kind: :objective,
        name: objective.text,
        position: objective.position,
        provenance: objective.provenance,
        basis: objective.basis,
        role: nil,
        creature_ids: objective.creature_ids,
        facts:
          facts([
            {"Event", objective.event_id},
            {"Objective", objective.id},
            {"Count", objective.count}
          ])
      }
    ]
  end

  defp objective_item(_objective), do: []

  defp creature_ids(id) when is_integer(id), do: [{"Creature", id}]

  defp creature_ids(%{} = ids) do
    for {label, key} <- [{"Normal creature", "normal"}, {"Veteran creature", "veteran"}],
        is_integer(ids[key]),
        do: {label, ids[key]}
  end

  defp creature_ids(_), do: []

  defp creature_name([{_, id} | _]), do: Names.name(:creature, id)
  defp creature_name([]), do: "Unnamed"

  @search_limit 15

  @doc """
  Creatures whose name holds `query` (or the creature with that id), as
  `{id, name}`: the instance's own first.
  """
  @spec search_creatures(String.t(), map()) :: [{non_neg_integer(), String.t()}]
  def search_creatures(query, instance) do
    query = query |> String.trim() |> String.downcase()

    cond do
      String.length(query) < 2 ->
        []

      Regex.match?(~r/\A\d+\z/, query) ->
        id = String.to_integer(query)

        case Store.get(:creatures, id) do
          {:ok, _} -> [{id, Names.name(:creature, id)}]
          :error -> []
        end

      true ->
        own =
          (instance["spawns"] || [])
          |> Enum.flat_map(&creature_ids(&1["creature_id"]))
          |> Enum.map(&elem(&1, 1))
          |> Enum.uniq()
          |> Enum.map(&{&1, Names.name(:creature, &1)})
          |> Enum.filter(fn {_, name} -> String.contains?(String.downcase(name), query) end)

        others =
          creature_index()
          |> Stream.filter(fn {id, _, lower} ->
            String.contains?(lower, query) and not List.keymember?(own, id, 0)
          end)
          |> Stream.map(fn {id, name, _} -> {id, name} end)

        own |> Stream.concat(others) |> Enum.take(@search_limit)
    end
  end

  # Every named creature, built on the first search and kept.
  defp creature_index do
    case :persistent_term.get({__MODULE__, :creatures}, nil) do
      nil ->
        index =
          for creature <- Store.list(:creatures),
              name = Names.text(Map.get(creature, :name_text_id)),
              name != nil,
              do: {creature.id, name, String.downcase(name)}

        index = Enum.sort(index)
        if index != [], do: :persistent_term.put({__MODULE__, :creatures}, index)
        index

      index ->
        index
    end
  end

  defp facts(pairs),
    do: for({label, value} <- pairs, value not in [nil, ""], do: {label, to_string(value)})
end
