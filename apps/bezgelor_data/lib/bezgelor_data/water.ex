defmodule BezgelorData.Water do
  @moduledoc """
  The water of a world: every water plane of the client's map tiles (the GtAW sub-chunks of the .area cells), read
  by `tools/terrain/extract_water.py` into one `<Map>.bzw` per map next to the terrain files
  (`BezgelorData.Terrain.dir/0`). Each triangle keeps its WorldWaterType id (8 lava, 6 and 10 poison, 4 tar, ...).

  `surface/3` lists the water surfaces over a point; `at/4` says whether a point is under water and in which liquid.
  Checked on the retail creatures: on NewCentral, the creatures neither the terrain nor the props carry above a
  Grimvault lake are under its surface (`tools/terrain/check_collision.py`). The client knows a drowning reason, but
  no table gives a drowning delay or damage, nor ties a liquid to damage: this module only says where the water is.

  A lookup reads the cell index once per map (`:persistent_term`) and the cell's triangles from the file.
  """

  alias BezgelorData.Terrain

  @magic "BZWT"
  @version 1

  @doc "The water surfaces over `{x, z}` in world `world_id`: `[{water_type_id, surface_y}]`, highest first."
  @spec surface(non_neg_integer(), number(), number()) :: [{non_neg_integer(), float()}]
  def surface(world_id, x, z) do
    with map when is_binary(map) <- Terrain.map_name(world_id),
         %{path: path, cells: cells} <- index(map),
         {off, count} <- Map.get(cells, {floor((x + 32_768) / 32), floor((z + 32_768) / 32)}),
         {:ok, bin} <- read(path, off, count * 40) do
      for <<type::little-32, ax::little-float-32, ay::little-float-32, az::little-float-32, bx::little-float-32,
            by::little-float-32, bz::little-float-32, cx::little-float-32, cy::little-float-32,
            cz::little-float-32 <- bin>>,
          h = height({ax, ay, az}, {bx, by, bz}, {cx, cy, cz}, x, z),
          h != nil,
          uniq: true do
        {type, Float.round(h, 2)}
      end
      |> Enum.sort_by(&(-elem(&1, 1)))
    else
      _ -> []
    end
  end

  @doc """
  `{:water, water_type_id, surface_y}` when `{x, y, z}` is under a water surface of world `world_id` (the lowest
  surface above the point: the water it is in), else nil.
  """
  @spec at(non_neg_integer(), number(), number(), number()) :: {:water, non_neg_integer(), float()} | nil
  def at(world_id, x, y, z) do
    case world_id |> surface(x, z) |> Enum.filter(fn {_t, h} -> h >= y end) |> Enum.min_by(&elem(&1, 1), fn -> nil end) do
      {type, h} -> {:water, type, h}
      nil -> nil
    end
  end

  # The height of a triangle straight above or below (x, z), or nil when (x, z) is outside it.
  defp height({ax, ay, az}, {bx, by, bz}, {cx, cy, cz}, x, z) do
    d = (bz - cz) * (ax - cx) + (cx - bx) * (az - cz)

    if abs(d) < 1.0e-8 do
      nil
    else
      l1 = ((bz - cz) * (x - cx) + (cx - bx) * (z - cz)) / d
      l2 = ((cz - az) * (x - cx) + (ax - cx) * (z - cz)) / d
      l3 = 1 - l1 - l2
      if l1 < -1.0e-5 or l2 < -1.0e-5 or l3 < -1.0e-5, do: nil, else: l1 * ay + l2 * by + l3 * cy
    end
  end

  defp read(path, off, size) do
    with {:ok, fd} <- :file.open(String.to_charlist(path), [:read, :raw, :binary]) do
      try do
        :file.pread(fd, off, size)
      after
        :file.close(fd)
      end
    end
  end

  defp index(map) do
    key = {__MODULE__, map}

    case :persistent_term.get(key, nil) do
      nil ->
        value = load_index(Path.join(Terrain.dir(), map <> ".bzw"))
        :persistent_term.put(key, value)
        value

      value ->
        value
    end
  end

  defp load_index(path) do
    with {:ok, fd} <- :file.open(String.to_charlist(path), [:read, :raw, :binary]),
         {:ok, <<@magic, @version::little-32, n::little-32>>} <- :file.pread(fd, 0, 12),
         {:ok, bin} <- :file.pread(fd, 12, n * 12) do
      :file.close(fd)
      cells = for <<x::little-16, z::little-16, off::little-32, count::little-32 <- bin>>, into: %{}, do: {{x, z}, {off, count}}
      %{path: path, cells: cells}
    else
      _ -> :none
    end
  end
end
