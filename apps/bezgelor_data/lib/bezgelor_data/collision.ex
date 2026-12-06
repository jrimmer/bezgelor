defmodule BezgelorData.Collision do
  @moduledoc """
  The solid surfaces of a world besides its terrain: buildings and interiors (.i3, and the .i3 of each .dgn with the
  .m3 props of its dressing) and the props of the map (the collision mesh of each .m3, header +0x490), read from the
  client's files by `tools/terrain/extract_collision.py` into one `<Map>.bzc` per map, next to the terrain files
  (`BezgelorData.Terrain.dir/0`).

  Checked on the retail creatures (`tools/terrain/check_collision.py`): on NewCentral, of 300 creatures the captures
  saw above the terrain, 169 stand on a .m3 collision triangle and 13 on a .i3 building triangle (median gap 0.00 m
  and 0.20 m).

  The file keeps every model once and its placements (position, rotation, scale); a 32 m cell lists the placements
  over it. A query brings the point into each placement's model frame and tests the model's triangles there. A map
  is read at its first query and kept (`:persistent_term`); a model's triangles are decoded at the first query that
  reaches it. Without a file for a map, `ground/5` is the terrain alone and `line_of_sight?/4` checks the terrain
  alone, as before.

    * `ground/5`: the highest solid surface under a point, at most `margin` above it (terrain or a triangle);
    * `line_of_sight?/4`: whether anything solid crosses the segment between two points, taken at eye height.
  """

  alias BezgelorData.Terrain

  @magic "BZCL"
  @version 2
  @cell 32
  @origin 32_768

  @doc """
  The highest solid surface (y) under `{x, y, z}` in world `world_id`: the terrain or a building / prop triangle,
  at most `margin` above `y` (a creature's feet slightly in a slope still find their ground). nil when nothing is
  under the point.
  """
  @spec ground(non_neg_integer(), number(), number(), number(), number()) :: float() | nil
  def ground(world_id, x, y, z, margin \\ 1.5) do
    terrain =
      case Terrain.height_at(world_id, x, z) do
        h when is_number(h) and h <= y + margin -> h
        _ -> nil
      end

    world_id
    |> placements_over(x, z)
    |> Enum.reduce(terrain, fn {model, pos, q, s}, best ->
      {lx, ly, lz} = local({x, y + margin, z}, pos, q, s)
      dir = rotate(conjugate(q), {0.0, -1.0, 0.0})

      model
      |> hits({lx, ly, lz}, dir)
      |> Enum.reduce(best, fn t, acc ->
        # t >= 0: under the start point (y + margin); t is in the model's units, the world distance is t * s
        h = y + margin - t * s
        if t >= 0 and (acc == nil or h > acc), do: h, else: acc
      end)
    end)
  end

  @doc """
  Whether nothing solid crosses the segment from `a` to `b` (`{x, y, z}`), both taken `eyes` metres above their
  point: the terrain (sampled every 2 m when both ends stand above it) and the building / prop triangles.
  `decor: false` lets the .m3 props through (only buildings and the terrain block).
  """
  @spec line_of_sight?(non_neg_integer(), tuple(), tuple(), keyword()) :: boolean()
  def line_of_sight?(world_id, {ax, ay, az}, {bx, by, bz}, opts \\ []) do
    eyes = Keyword.get(opts, :eyes, 1.5)
    decor = Keyword.get(opts, :decor, true)
    a = {ax, ay + eyes, az}
    b = {bx, by + eyes, bz}
    # terrain: false when the caller checks the terrain itself (BezgelorWorld.Sight)
    (not Keyword.get(opts, :terrain, true) or terrain_clear?(world_id, a, b, ay, by)) and
      models_clear?(world_id, a, b, decor)
  end

  # ---- the terrain along the segment ----------------------------------------------------------------------------

  defp terrain_clear?(world_id, {ax, ay, az} = a, {bx, by, bz}, feet_a, feet_b) do
    {dx, dy, dz} = {bx - ax, by - ay, bz - az}
    len = :math.sqrt(dx * dx + dz * dz)
    ha = Terrain.height_at(world_id, ax, az)
    hb = Terrain.height_at(world_id, bx, bz)
    # Only above the ground at both ends: under the terrain (caves, interiors set lower) it does not count.
    surface = (ha == nil or ha <= feet_a + 0.5) and (hb == nil or hb <= feet_b + 0.5)

    not surface or len < 3.0 or
      Enum.all?(Stream.iterate(2.0, &(&1 + 2.0)) |> Enum.take_while(&(&1 < len - 1.0)), fn t ->
        f = t / len
        h = Terrain.height_at(world_id, ax + dx * f, az + dz * f)
        h == nil or h <= elem(a, 1) + dy * f
      end)
  end

  # ---- the models crossing the segment --------------------------------------------------------------------------

  defp models_clear?(world_id, {ax, ay, az} = a, {bx, by, bz}, decor) do
    d = {bx - ax, by - ay, bz - az}
    len = :math.sqrt(elem(d, 0) * elem(d, 0) + elem(d, 2) * elem(d, 2))
    steps = max(1, ceil(len / 8))

    cells =
      for i <- 0..steps, uniq: true do
        f = i / steps
        cell_of(ax + elem(d, 0) * f, az + elem(d, 2) * f)
      end

    placements = cells |> Enum.flat_map(&placements_in(world_id, &1)) |> Enum.uniq()

    Enum.all?(placements, fn {model, pos, q, s} ->
      (not decor and decor?(model)) or
        model
        |> hits(local(a, pos, q, s), scale(rotate(conjugate(q), d), 1 / s))
        |> Enum.all?(fn t -> t <= 0.02 or t >= 0.98 end)
    end)
  end

  # ---- triangles of one model -----------------------------------------------------------------------------------

  # Parameters t of every triangle of `model` the line `o + t * dir` crosses (Moller-Trumbore), any t.
  defp hits({map, index}, o, dir) do
    {_decor, tris} = model(map, index)

    Enum.flat_map(tris, fn {a, e1, e2} ->
      p = cross(dir, e2)
      det = dot(e1, p)

      if abs(det) < 1.0e-9 do
        []
      else
        inv = 1 / det
        s = sub(o, a)
        u = dot(s, p) * inv

        if u < 0 or u > 1 do
          []
        else
          q = cross(s, e1)
          v = dot(dir, q) * inv
          if v < 0 or u + v > 1, do: [], else: [dot(e2, q) * inv]
        end
      end
    end)
  end

  defp decor?({map, index}), do: elem(model(map, index), 0)

  # The model's triangles as {a, b - a, c - a}, decoded once.
  defp model(map, index) do
    key = {__MODULE__, map, :model, index}

    case :persistent_term.get(key, nil) do
      nil ->
        %{bin: bin, models: models} = load(map)
        {off, nv, nt, flags} = elem(models, index)
        verts = for <<x::little-float-32, y::little-float-32, z::little-float-32 <- binary_part(bin, off, nv * 12)>>, do: {x, y, z}
        verts = List.to_tuple(verts)

        tris =
          for <<i::little-32, j::little-32, k::little-32 <- binary_part(bin, off + nv * 12, nt * 12)>> do
            a = elem(verts, i)
            {a, sub(elem(verts, j), a), sub(elem(verts, k), a)}
          end

        value = {flags == 1, tris}
        :persistent_term.put(key, value)
        value

      value ->
        value
    end
  end

  # ---- the map file ---------------------------------------------------------------------------------------------

  defp placements_over(world_id, x, z), do: placements_in(world_id, cell_of(x, z))

  defp placements_in(world_id, cell) do
    case Terrain.map_name(world_id) do
      nil ->
        []

      map ->
        case load(map) do
          %{cells: cells, instances: instances} ->
            for i <- Map.get(cells, cell, []) do
              {model, pos, q, s} = elem(instances, i)
              {{map, model}, pos, q, s}
            end

          _ ->
            []
        end
    end
  end

  defp cell_of(x, z), do: {floor((x + @origin) / @cell), floor((z + @origin) / @cell)}

  defp load(map) do
    key = {__MODULE__, map}

    case :persistent_term.get(key, nil) do
      nil ->
        value = read(map)
        :persistent_term.put(key, value)
        value

      value ->
        value
    end
  end

  defp read(map) do
    path = Path.join(Terrain.dir(), map <> ".bzc")

    with {:ok, bin} <- File.read(path),
         <<@magic, @version::little-32, nm::little-32, ni::little-32, nc::little-32, _::binary>> <- bin do
      {models, off} = read_models(bin, 20, nm, [])
      {instances, off} = read_instances(bin, off, ni, [])
      cells = read_cells(bin, off, nc, %{})
      %{bin: bin, models: models, instances: instances, cells: cells}
    else
      _ -> :none
    end
  end

  defp read_models(_bin, off, 0, acc), do: {acc |> Enum.reverse() |> List.to_tuple(), off}

  defp read_models(bin, off, n, acc) do
    <<nv::little-32, nt::little-32, flags::little-32>> = binary_part(bin, off, 12)
    read_models(bin, off + 12 + nv * 12 + nt * 12, n - 1, [{off + 12, nv, nt, flags} | acc])
  end

  defp read_instances(_bin, off, 0, acc), do: {acc |> Enum.reverse() |> List.to_tuple(), off}

  defp read_instances(bin, off, n, acc) do
    <<m::little-32, px::little-float-32, py::little-float-32, pz::little-float-32, qx::little-float-32,
      qy::little-float-32, qz::little-float-32, qw::little-float-32, s::little-float-32>> = binary_part(bin, off, 36)

    read_instances(bin, off + 36, n - 1, [{m, {px, py, pz}, {qx, qy, qz, qw}, s} | acc])
  end

  defp read_cells(_bin, _off, 0, acc), do: acc

  defp read_cells(bin, off, n, acc) do
    <<x::little-16, z::little-16, count::little-32>> = binary_part(bin, off, 8)
    ids = for <<i::little-32 <- binary_part(bin, off + 8, count * 4)>>, do: i
    read_cells(bin, off + 8 + count * 4, n - 1, Map.put(acc, {x, z}, ids))
  end

  # ---- vectors --------------------------------------------------------------------------------------------------

  # A world point in a placement's model frame: rot(conj(q), p - position) / scale.
  defp local(p, pos, q, s), do: p |> sub(pos) |> then(&rotate(conjugate(q), &1)) |> scale(1 / s)

  defp conjugate({x, y, z, w}), do: {-x, -y, -z, w}

  defp rotate({qx, qy, qz, qw}, {vx, vy, vz}) do
    {tx, ty, tz} = {2 * (qy * vz - qz * vy), 2 * (qz * vx - qx * vz), 2 * (qx * vy - qy * vx)}
    {vx + qw * tx + qy * tz - qz * ty, vy + qw * ty + qz * tx - qx * tz, vz + qw * tz + qx * ty - qy * tx}
  end

  defp sub({a, b, c}, {d, e, f}), do: {a - d, b - e, c - f}
  defp scale({a, b, c}, k), do: {a * k, b * k, c * k}
  defp dot({a, b, c}, {d, e, f}), do: a * d + b * e + c * f
  defp cross({a, b, c}, {d, e, f}), do: {b * f - c * e, c * d - a * f, a * e - b * d}
end
