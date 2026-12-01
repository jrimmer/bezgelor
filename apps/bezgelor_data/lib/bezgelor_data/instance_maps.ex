defmodule BezgelorData.InstanceMaps do
  @moduledoc """
  The client's maps of a world, for Holotable (`docs/design/holotable.md`).

  A world's levels are its `MapZone` rows (`MapZoneWorldJoin`). Each level has
  a square image, `maps/<folder>.png` in the extracted data directory
  (`tools/extract/extract_maps.py`), and this module places world positions on
  it: `u` runs left to right and `v` top to bottom, both 0 to 1 across the
  image.

  A position's level (`level_of/2`) is that of the nearest client
  `WorldLocation2` whose world zone belongs to a level. Locations have a
  height, so a cave under another level is told apart, which the terrain's
  zone ids (`BezgelorData.ZoneMap`) cannot do.
  """

  alias BezgelorData.{DataDir, Lore, Store}

  # A MapZone hex is 48 m wide (column to column) and 32 * sqrt(3) m tall; hex
  # 0 starts 64 grids of 512 m west and north of the origin (`Lore.hex_of/1`).
  @column 48
  @row 32 * :math.sqrt(3)
  @origin 64 * 512

  @settings_file "designed_holotable.json"

  @type level :: %{
          id: pos_integer(),
          folder: String.t(),
          name_text_id: non_neg_integer(),
          parent_id: non_neg_integer(),
          world_zone_id: non_neg_integer(),
          center: {float(), float()},
          side: float()
        }

  @doc "The levels of a world, top-level maps first; `[]` when it has none."
  @spec levels(non_neg_integer()) :: [level()]
  def levels(world_id),
    do: cached({:levels, world_id}, fn -> load_levels(world_id) end)

  defp load_levels(world_id) do
    for(j <- Store.list(:map_zone_world_joins), j.worldId == world_id, do: j.mapZoneId)
    |> Enum.uniq()
    |> Enum.map(&Lore.map_zone/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.sort_by(&{&1.mapZoneIdParent != 0, &1.id})
    |> Enum.map(&level/1)
  end

  # The image is the square around the level's hex rectangle, centred on it.
  defp level(row) do
    west = row.hexMinX * @column - @origin
    east = (row.hexLimX + 1) * @column - @origin
    north = (row.hexMinY - 0.5) * @row - @origin
    south = (row.hexLimY + 0.5) * @row - @origin

    %{
      id: row.id,
      folder: row.folder,
      name_text_id: row.localizedTextIdName,
      parent_id: row.mapZoneIdParent,
      world_zone_id: row.worldZoneId,
      center: {(west + east) / 2, (north + south) / 2},
      side: max(east - west, south - north) / 1
    }
  end

  @doc "Where world `{x, z}` is on a level's image: `{u, v}`."
  @spec to_image(level(), {number(), number()}) :: {float(), float()}
  def to_image(%{center: {cx, cz}, side: side}, {x, z}),
    do: {0.5 + (x - cx) / side, 0.5 + (z - cz) / side}

  @doc "The world `{x, z}` at image point `{u, v}` of a level."
  @spec to_world(level(), {number(), number()}) :: {float(), float()}
  def to_world(%{center: {cx, cz}, side: side}, {u, v}),
    do: {cx + (u - 0.5) * side, cz + (v - 0.5) * side}

  @doc """
  The level (MapZone id) a world position is on. A world with one level has no
  question to answer. Otherwise `:unknown` when no location of a level is within
  the radius (`level_radius_m`, heights counted `level_vertical_weight` times).
  """
  @spec level_of(non_neg_integer(), {number(), number(), number()}) ::
          {:ok, pos_integer()} | :unknown
  def level_of(world_id, {_, _, _} = position) do
    case levels(world_id) do
      [] -> :unknown
      [only] -> {:ok, only.id}
      levels -> nearest(anchors(world_id, levels), position, settings())
    end
  end

  # The world's locations that belong to a level, as `{position, map_zone_id}`.
  defp anchors(world_id, levels) do
    cached({:anchors, world_id}, fn ->
      by_zone = for l <- levels, l.world_zone_id > 0, into: %{}, do: {l.world_zone_id, l.id}

      for loc <- BezgelorData.world_locations_for_world(world_id),
          id <- [level_of_zone(loc.worldZoneId, by_zone, 0)],
          id != nil,
          do: {{loc.position0, loc.position1, loc.position2}, id}
    end)
  end

  # A location's zone, or the nearest of its parent zones, that a level shows.
  defp level_of_zone(zone_id, _by_zone, depth) when zone_id in [nil, 0] or depth > 12, do: nil

  defp level_of_zone(zone_id, by_zone, depth) do
    case Map.fetch(by_zone, zone_id) do
      {:ok, id} ->
        id

      :error ->
        case Store.get(:zones, zone_id) do
          {:ok, zone} -> level_of_zone(Map.get(zone, :parent_zone_id), by_zone, depth + 1)
          :error -> nil
        end
    end
  end

  defp nearest(anchors, {x, y, z}, %{radius: radius, vertical_weight: weight}) do
    anchors
    |> Enum.map(fn {{ax, ay, az}, id} ->
      {:math.sqrt((ax - x) ** 2 + (az - z) ** 2 + ((ay - y) * weight) ** 2), id}
    end)
    |> Enum.min(fn -> nil end)
    |> case do
      {distance, id} when distance <= radius -> {:ok, id}
      _ -> :unknown
    end
  end

  @doc """
  The image file of a level's folder, `:error` when it has not been extracted
  or the name is not a map folder's (letters and digits only).
  """
  @spec image_path(String.t()) :: {:ok, String.t()} | :error
  def image_path(folder) when is_binary(folder) do
    path = Path.join([DataDir.extracted(), "maps", folder <> ".png"])

    if Regex.match?(~r/\A[A-Za-z0-9]+\z/, folder) and File.regular?(path),
      do: {:ok, path},
      else: :error
  end

  defp settings do
    cached(:settings, fn ->
      doc = DataDir.resolve(@settings_file) |> File.read!() |> Jason.decode!()
      %{radius: doc["level_radius_m"], vertical_weight: doc["level_vertical_weight"]}
    end)
  end

  defp cached(key, build) do
    case :persistent_term.get({__MODULE__, key}, :none) do
      :none ->
        value = build.()
        # Static data not loaded yet: don't cache an empty answer.
        if value != [], do: :persistent_term.put({__MODULE__, key}, value)
        value

      value ->
        value
    end
  end
end
