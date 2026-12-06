defmodule BezgelorData.Terrain do
  @moduledoc """
  Terrain height at a point of a world, from the client's own map files.

  A world map (World.assetPath, `Map\\Eastern`) is a grid of 512 m areas, each
  of 16 x 16 cells of 32 m with a heightmap of 17 x 17 vertices 2 m apart
  (NexusForever.IO.Area, which reads the same files for NexusForever's .nfmap;
  `tools/terrain/extract_terrain.py` writes them as one `<Map>.bzt` per map).
  The height between vertices is interpolated on the cell's two triangles, as
  NexusForever's MapFileCell.GetTerrainHeight does.

  Only the terrain: not buildings, bridges, props or water. Checked against
  the captured creature spawns of the Eastern map: 16,106 of 24,813 within
  0.5 m of the terrain (the rest fly, swim, stand on structures or are in caves;
  docs/research/2026-10-14-flyer-death-fall.md).

  The files are generated from a client installation and are not part of the
  repository. Their directory is `config :bezgelor_data, :terrain_dir`, else
  `BEZGELOR_TERRAIN_DIR`, else `$XDG_DATA_HOME/bezgelor/terrain`
  (`~/.local/share/bezgelor/terrain`). Without a file
  for a map, `height/3` returns nil (and logs that once per map), and callers
  keep what they did without terrain.

  A lookup opens the file and reads three small blocks (grid offset, cell
  offset, 578 bytes of heights): microseconds, no process, no memory held.
  """

  require Logger

  alias BezgelorData.Store

  @magic "BZTR"
  @version 1
  @grids 128
  @origin 64
  @grid_size 512
  @cell_size 32
  @cell_bytes 17 * 17 * 2

  @doc "The terrain directory (see the module doc)."
  @spec dir() :: String.t()
  def dir do
    Application.get_env(:bezgelor_data, :terrain_dir) ||
      System.get_env("BEZGELOR_TERRAIN_DIR") ||
      Path.join([data_home(), "bezgelor", "terrain"])
  end

  defp data_home do
    case System.get_env("XDG_DATA_HOME") do
      dir when is_binary(dir) and dir != "" -> dir
      _ -> Path.join([System.user_home!(), ".local", "share"])
    end
  end

  @doc "The map name of a world (World.assetPath without `Map\\`), or nil."
  @spec map_name(non_neg_integer()) :: String.t() | nil
  def map_name(world_id) do
    case Store.get_world(world_id) do
      {:ok, %{assetPath: path}} when is_binary(path) and path != "" ->
        path |> String.split(["\\", "/"]) |> List.last()

      _ ->
        nil
    end
  rescue
    _ -> nil
  end

  @doc """
  Terrain height (y) under `{x, z}` in world `world_id`, or nil when the map
  has no terrain file or no heightmap there.
  """
  @spec height_at(non_neg_integer(), number(), number()) :: float() | nil
  def height_at(world_id, x, z) do
    case map_name(world_id) do
      nil -> nil
      map -> height(map, x, z)
    end
  end

  @doc "Terrain height under `{x, z}` on map `map` (`\"Eastern\"`), or nil."
  @spec height(String.t(), number(), number()) :: float() | nil
  def height(map, x, z) when is_binary(map) and is_number(x) and is_number(z) do
    tx = x + @origin * @grid_size
    tz = z + @origin * @grid_size
    gx = floor(tx / @grid_size)
    gz = floor(tz / @grid_size)

    if gx in 0..(@grids - 1) and gz in 0..(@grids - 1) do
      path = Path.join(dir(), map <> ".bzt")

      case :file.open(String.to_charlist(path), [:read, :raw, :binary]) do
        {:ok, fd} ->
          try do
            read_height(fd, map, gx, gz, tx, tz)
          after
            :file.close(fd)
          end

        {:error, reason} ->
          missing(map, path, reason)
          nil
      end
    end
  end

  def height(_map, _x, _z), do: nil

  @doc """
  Terrain heights under each `{x, z}` of `points` on map `map`, in order (nil
  where there is none), reading the file once: for a line of sight's samples.
  All nil when the map has no file.
  """
  @spec heights(String.t(), [{number(), number()}]) :: [float() | nil]
  def heights(map, points) when is_binary(map) and is_list(points) do
    path = Path.join(dir(), map <> ".bzt")

    case :file.open(String.to_charlist(path), [:read, :raw, :binary]) do
      {:ok, fd} ->
        try do
          Enum.map(points, fn {x, z} -> point_height(fd, map, x, z) end)
        after
          :file.close(fd)
        end

      {:error, reason} ->
        missing(map, path, reason)
        Enum.map(points, fn _ -> nil end)
    end
  end

  defp point_height(fd, map, x, z) do
    tx = x + @origin * @grid_size
    tz = z + @origin * @grid_size
    gx = floor(tx / @grid_size)
    gz = floor(tz / @grid_size)

    if gx in 0..(@grids - 1) and gz in 0..(@grids - 1), do: read_height(fd, map, gx, gz, tx, tz)
  end

  defp read_height(fd, map, gx, gz, tx, tz) do
    cx = rem(floor(tx / @cell_size), 16)
    cz = rem(floor(tz / @cell_size), 16)

    with {:ok, <<@magic, @version::little-32>>} <- :file.pread(fd, 0, 8),
         {:ok, grid} when grid > 0 <- read_u32(fd, 8 + (gz * @grids + gx) * 4),
         {:ok, cell} when cell > 0 <- read_u32(fd, grid + (cz * 16 + cx) * 4),
         {:ok, <<heights::binary-size(@cell_bytes)>>} <- :file.pread(fd, cell, @cell_bytes) do
      interpolate(heights, tx, tz)
    else
      {:ok, <<_::binary-size(8)>>} ->
        missing(map, "#{map}.bzt", :bad_version)
        nil

      _ ->
        nil
    end
  end

  defp read_u32(fd, offset) do
    case :file.pread(fd, offset, 4) do
      {:ok, <<value::little-32>>} -> {:ok, value}
      other -> other
    end
  end

  @doc false
  # Height in a cell's 17 x 17 raw heights (z outer, x inner; (value & 0x7FFF) / 8 - 2048)
  # at true coordinates `tx`, `tz` (world + 64 * 512): NexusForever
  # MapFileCell.GetTerrainHeight. Bit 0x8000 of a height marks a hole (no terrain at
  # that point: a ship, a space map, a cave mouth): nil there, as with no cell.
  @spec interpolate(binary(), number(), number()) :: float() | nil
  def interpolate(heights, tx, tz) do
    vx = floor(tx / 2)
    vz = floor(tz / 2)
    lx = rem(vx, 16)
    lz = rem(vz, 16)
    sx = tx / 2 - vx
    sz = tz / 2 - vz

    p1 = vertex(heights, lx + 1, lz)
    p2 = vertex(heights, lx, lz + 1)

    if sx + sz < 1 do
      p0 = vertex(heights, lx, lz)
      if nil in [p0, p1, p2], do: nil, else: p0 + (p1 - p0) * sx + (p2 - p0) * sz
    else
      p3 = vertex(heights, lx + 1, lz + 1)
      if nil in [p1, p2, p3], do: nil, else: p3 + (p1 - p3) * (1 - sz) + (p2 - p3) * (1 - sx)
    end
  end

  defp vertex(heights, x, z) do
    offset = (z * 17 + x) * 2
    <<_::binary-size(offset), raw::little-16, _::binary>> = heights
    if Bitwise.band(raw, 0x8000) != 0, do: nil, else: raw / 8 - 2048
  end

  # Logged once per map and reason, so a server without terrain files says so
  # without repeating it on every lookup.
  defp missing(map, path, reason) do
    key = {__MODULE__, :missing, map}

    if :persistent_term.get(key, nil) != reason do
      :persistent_term.put(key, reason)

      Logger.warning(
        "[Terrain] no terrain for map #{map} (#{path}: #{inspect(reason)}); " <>
          "generate it with tools/terrain/extract_terrain.py"
      )
    end
  end
end
