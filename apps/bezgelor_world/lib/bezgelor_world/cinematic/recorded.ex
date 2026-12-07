defmodule BezgelorWorld.Cinematic.Recorded do
  @moduledoc """
  Cinematics kept as their full message list (`priv/data/cinematics/<name>.json` of `bezgelor_data`): every
  ServerCinematic* message in order with its fields, played back as they are. When played, a field that named
  the watching player (`"$player"`) takes the viewer's guid, and the ids the cinematic makes for itself (its
  actors' and missiles' unit ids, its visual effects' unique ids) take fresh ids (`Cinematic.next_id/0`), the
  same id each time it appears, so the actors and effects it refers to stay its own.

  `cinematic(name)` gives a `%BezgelorWorld.Cinematic{}` whose `packets/2` are those messages.
  """

  alias BezgelorProtocol.Packets.World
  alias BezgelorWorld.Cinematic

  # Fields whose value is an id the cinematic makes for itself.
  @own_ids %{
    "ActorAdd" => "unit_id",
    "MissileActorAdd" => "missile_actor_unit_id",
    "VisualEffectAdd" => "visual_effect_unique_id"
  }

  @doc "The recorded cinematic `name` (nil when there is no such file)."
  @spec cinematic(String.t()) :: Cinematic.t() | nil
  def cinematic(name) do
    case load(name) do
      {:ok, %{"duration" => duration, "messages" => messages} = doc} ->
        %Cinematic{duration: duration, recorded: anchor(doc["player_position"]) ++ messages}

      _ ->
        nil
    end
  end

  @doc "The message structs of recorded `messages` for `viewer` (its guid in place of `\"$player\"`)."
  @spec packets([map()], map()) :: [struct()]
  def packets(messages, viewer) do
    viewer = Map.put(viewer, :offset, offset(messages, viewer))

    ids =
      for %{"message" => m, "fields" => f} <- messages,
          field = Map.get(@own_ids, m),
          id = Map.get(f, field),
          is_integer(id),
          into: %{},
          do: {id, Cinematic.next_id()}

    for %{"message" => m, "fields" => f} <- messages,
        module = Module.concat(World, "ServerCinematic" <> m),
        Code.ensure_loaded?(module),
        do: build(module, f, ids, viewer)
  end

  defp build(module, fields, ids, viewer) do
    defaults = Map.from_struct(struct(module))

    values =
      for {key, default} <- defaults, key != :__struct__, into: %{} do
        raw = Map.get(fields, Atom.to_string(key), default)
        {key, raw |> convert(default, ids, viewer) |> moved(key, viewer)}
      end

    struct(module, values)
  end

  # A scene is its actors placed around the filmed player (`player_position`): played for another player, in any
  # world, every placed position (never a zero one: "on its unit") moves by the difference, so the scene stands
  # around the viewer. The anchor rides at the head of the message list as an `_anchor` entry (no
  # ServerCinematic module: never sent).
  defp anchor([x, y, z]), do: [%{"message" => "_anchor", "fields" => %{"position" => [x, y, z]}}]
  defp anchor(_), do: []

  defp offset([%{"message" => "_anchor", "fields" => %{"position" => [ax, ay, az]}} | _], %{position: {x, y, z}}),
    do: {x - ax, y - ay, z - az}

  defp offset(_messages, _viewer), do: {0.0, 0.0, 0.0}

  defp moved({x, y, z}, :position, %{offset: {dx, dy, dz}}) when x != 0 or y != 0 or z != 0,
    do: {x + dx, y + dy, z + dz}

  defp moved(value, _key, _viewer), do: value

  defp convert("$player", _default, _ids, viewer), do: Map.get(viewer, :guid, 0)
  defp convert(v, default, _ids, _viewer) when is_boolean(default), do: v not in [0, false, nil]
  defp convert([x, y, z], {_, _, _}, _ids, _viewer), do: {x / 1, y / 1, z / 1}
  defp convert(v, default, _ids, _viewer) when is_float(default) and is_number(v), do: v / 1
  defp convert(v, _default, ids, _viewer) when is_integer(v), do: Map.get(ids, v, v)
  defp convert(v, _default, _ids, _viewer), do: v

  defp load(name) do
    path = Path.join([Application.app_dir(:bezgelor_data, "priv"), "data", "cinematics", name <> ".json"])

    with {:ok, body} <- File.read(path), do: Jason.decode(body)
  end
end
