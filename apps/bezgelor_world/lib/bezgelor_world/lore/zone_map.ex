defmodule BezgelorWorld.Lore.ZoneMap do
  @moduledoc """
  The zone maps a character has revealed by walking (pure; NexusForever
  `ZoneMapManager` / `ZoneMap`).

  The state maps a MapZone id to the set of its revealed hex group ids. A
  MapZone is a grid of hexes; its MapZoneHexGroups are sets of hexes that are
  revealed together. Standing within one hex of any hex of a group reveals the
  whole group (NexusForever's "+/-1 is for proximity").

  ServerZoneMap carries one bit per hex of the whole grid, row by row from
  `hexMinX` / `hexMinY`, least significant bit first within a byte, for the
  revealed groups' hexes.
  """

  import Bitwise

  alias BezgelorData.Lore
  alias BezgelorProtocol.Packets.World.Lore.ZoneMap, as: ZoneMapPacket

  @type t :: %{non_neg_integer() => MapSet.t(non_neg_integer())}

  @doc "A state from stored hex groups (`%{zone_map_id => [hex_group_id]}`)."
  @spec new(%{non_neg_integer() => [non_neg_integer()]}) :: t()
  def new(groups), do: Map.new(groups, fn {zone, ids} -> {zone, MapSet.new(ids)} end)

  @doc "Stored form: `%{zone_map_id => [hex_group_id]}`."
  @spec to_groups(t()) :: %{non_neg_integer() => [non_neg_integer()]}
  def to_groups(state), do: Map.new(state, fn {zone, set} -> {zone, Enum.sort(set)} end)

  @doc """
  The MapZone for a place: the zone map of the WorldZone `zone_id` (or its
  nearest ancestor that has one), else the one of the world
  (MapZoneWorldJoin), else nil (NexusForever `OnZoneUpdate`).
  """
  @spec map_zone_for(non_neg_integer() | nil, non_neg_integer() | nil) :: non_neg_integer() | nil
  def map_zone_for(world_zone_id, world_id) do
    Lore.map_zone_of_world_zone(world_zone_id) || Lore.map_zone_of_world(world_id)
  end

  @doc """
  The player stands at `position` in `map_zone_id`: reveal the groups that
  have a hex within one of the player's. `{state, [newly revealed group ids]}`.
  """
  @spec explore(t(), non_neg_integer(), {number(), number(), number()}) :: {t(), [non_neg_integer()]}
  def explore(state, map_zone_id, position) do
    {x, y} = Lore.hex_of(position)
    known = Map.get(state, map_zone_id, MapSet.new())
    index = Lore.hex_index(map_zone_id)

    fresh =
      for dx <- -1..1,
          dy <- -1..1,
          group <- Map.get(index, {x + dx, y + dy}, []),
          not MapSet.member?(known, group),
          uniq: true,
          do: group

    case fresh do
      [] -> {state, []}
      _ -> {Map.put(state, map_zone_id, MapSet.union(known, MapSet.new(fresh))), Enum.sort(fresh)}
    end
  end

  @doc "Reveal a whole zone map (admin): `{state, newly revealed group ids}`."
  @spec reveal_all(t(), non_neg_integer()) :: {t(), [non_neg_integer()]}
  def reveal_all(state, map_zone_id) do
    all = map_zone_id |> Lore.hex_groups() |> Map.keys() |> MapSet.new()
    known = Map.get(state, map_zone_id, MapSet.new())
    fresh = MapSet.difference(all, known)
    if MapSet.size(fresh) == 0, do: {state, []}, else: {Map.put(state, map_zone_id, MapSet.union(known, fresh)), Enum.sort(fresh)}
  end

  @doc "Hide one zone map (`:all` for every one): `{state, hidden map zone ids}`."
  @spec hide(t(), non_neg_integer() | :all) :: {t(), [non_neg_integer()]}
  def hide(state, :all), do: {%{}, Map.keys(state)}
  def hide(state, map_zone_id), do: if(Map.has_key?(state, map_zone_id), do: {Map.delete(state, map_zone_id), [map_zone_id]}, else: {state, []})

  @doc "Percent of a zone map's hexes revealed (NexusForever `GetExploredPercent`: floor)."
  @spec percent(t(), non_neg_integer()) :: non_neg_integer()
  def percent(state, map_zone_id) do
    {seen, total} = hex_counts(state, map_zone_id)
    if total == 0, do: 0, else: div(seen * 100, total)
  end

  @doc "Exact percent of a zone map's hexes revealed (a float; 0.0 for a map without hexes)."
  @spec explored(t(), non_neg_integer()) :: float()
  def explored(state, map_zone_id) do
    {seen, total} = hex_counts(state, map_zone_id)
    if total == 0, do: 0.0, else: seen * 100 / total
  end

  defp hex_counts(state, map_zone_id) do
    groups = Lore.hex_groups(map_zone_id)
    total = groups |> Map.values() |> Enum.map(&length/1) |> Enum.sum()
    known = Map.get(state, map_zone_id, MapSet.new())
    seen = for({id, hexes} <- groups, MapSet.member?(known, id), do: length(hexes)) |> Enum.sum()
    {seen, total}
  end

  @doc "Is every hex group of the zone map revealed (NexusForever `IsComplete`)?"
  @spec complete?(t(), non_neg_integer()) :: boolean()
  def complete?(state, map_zone_id) do
    groups = Lore.hex_groups(map_zone_id)
    groups != %{} and MapSet.size(Map.get(state, map_zone_id, MapSet.new())) >= map_size(groups)
  end

  @doc "The ServerZoneMap for a zone map's revealed groups."
  @spec packet(t(), non_neg_integer()) :: struct() | nil
  def packet(state, map_zone_id) do
    case Lore.map_zone(map_zone_id) do
      nil -> nil
      zone -> %ZoneMapPacket{zone_map_id: map_zone_id, bits: bitmap(zone, Map.get(state, map_zone_id, MapSet.new()))}
    end
  end

  @doc "ServerZoneMap packets for every revealed zone map (login)."
  @spec packets(t()) :: [struct()]
  def packets(state) do
    for {zone, _} <- Enum.sort(state), packet = packet(state, zone), packet != nil, do: packet
  end

  @doc false
  @spec bitmap(map(), MapSet.t()) :: binary()
  def bitmap(zone, groups) do
    width = zone.hexLimX - zone.hexMinX + 1
    height = zone.hexLimY - zone.hexMinY + 1
    size = width * height
    index = Lore.hex_groups(zone.id)

    bits =
      for {group, hexes} <- index, MapSet.member?(groups, group), {x, y} <- hexes, reduce: MapSet.new() do
        acc ->
          bit = (y - zone.hexMinY) * width + (x - zone.hexMinX)
          if bit >= 0 and bit < size, do: MapSet.put(acc, bit), else: acc
      end

    bytes = div(size + 7, 8)

    for byte <- 0..(bytes - 1), into: <<>> do
      value = Enum.reduce(0..7, 0, fn i, v -> if MapSet.member?(bits, byte * 8 + i), do: v ||| 1 <<< i, else: v end)
      <<value>>
    end
  end
end
