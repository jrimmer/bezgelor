defmodule BezgelorWorld.Cinematic.ArkshipScene do
  @moduledoc """
  The arkship cinematics, built the same way: no recording exists, so each scene is its client data put in
  order. A scene names

    * `:duration`: the length of its scene sound (the `gcNNN` / `dcNNN` SoundFX VisualEffect, measured in the
      sound banks);
    * `:cameras`: `{spline2_id, delay_ms}`, the world's camera splines of that place, one after the other
      (each lasts its nodes' frame times);
    * `:sounds`: `{visual_effect_id, delay_ms}` on the viewer: the scene sound at 0 and the voiced lines
      (`Play_Cinematic_<code>_<speaker>_NN` VisualEffects) one after the other, 0.5 s apart.

  The order of the cameras and of the lines is the rows' (their ids and `_NN` numbers); the spacing is
  designed. 1.5 s transitions in and out, as the recorded spline-camera cinematics.
  """
  import BezgelorWorld.Cinematic

  @gap 500

  @doc "A cinematic for `viewer` from a scene."
  def build(viewer, %{duration: duration, cameras: cameras, sounds: sounds}) do
    c =
      new(id: 0, duration: duration, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 1500, 0, 1500))
      |> end_transition(transition(duration - 1500, 0x0, 0))
      |> scale_transition(2, 1500, 0, 1500)

    cameras
    |> Enum.reduce(c, fn {spline, delay}, c ->
      add_camera(c, spline_camera(spline, 0, delay, 1.0) |> camera_transition(delay, 0, 1500, 0, 1500))
    end)
    |> add_keyframes(for {ve, delay} <- sounds, do: visual_effect(ve, viewer.guid, delay: delay))
  end

  @doc """
  A scene built as the recorded retail ones are: its actors (the `GCNNN - ...` Creature2 scene models) stand at
  the viewer's position (the scene is self-contained: stage, props and camera rig), the camera rides the camera
  actor's attachments `first_attach`, `first_attach + 1`, ... from each cut's start (the cut table of the camera
  model, `.m3`), and the sounds play on the viewer. `scene`: `:duration`, `:actors` (Creature2 ids), `:camera`
  (index in `:actors`), `:cuts` (ms), `:first_attach` (7 in the recorded scenes), `:sounds`, and `:player_on` (index
  of the scene's "Player" actor: the player's character rides it).
  """
  def build_actors(viewer, %{duration: duration, actors: ids, camera: index, cuts: cuts, sounds: sounds} = scene) do
    position = Map.get(viewer, :position, {0.0, 0.0, 0.0})
    actors = for id <- ids, do: actor(id, 0x6, :math.pi(), position)
    rig = Enum.at(actors, index)
    first = Map.get(scene, :first_attach, 7)

    camera =
      cuts
      |> Enum.with_index()
      |> Enum.reduce([], fn {at, i}, cam ->
        cam |> camera_attach(rig, at, first + i) |> camera_transition(at, 0, 1500, 0, 1500)
      end)

    c =
      new(id: 0, duration: duration, flags: 0x7, cancel: 2)
      |> start_transition(transition(0, 0x1, 2, 1500, 0, 1500))
      |> end_transition(transition(duration - 1500, 0x0, 0))
      |> scale_transition(2, 1500, 0, 1500)

    # The player's own character, as the recorded scenes show it (GC195: an actor of creature 0 with flags 7, put
    # on the scene's "Player" actor at attachment 21): the scene's Player model is only the animated stand it rides.
    c =
      case Map.get(scene, :player_on) do
        nil -> c
        i -> set_player_actor(c, Enum.at(actors, i), position, 21)
      end

    actors
    |> Enum.reduce(c, &add_actor(&2, &1))
    |> add_camera(camera)
    |> add_keyframes(for {ve, delay} <- sounds, do: visual_effect(ve, viewer.guid, delay: delay))
    |> subtitles(Map.get(scene, :texts, []))
  end

  @doc """
  The scene sound at 0, then each voiced line (`{visual_effect_id, length_ms, [{text_id, characters}]}`) one after
  the other from `start` ms, with its subtitles (the cinematic's LocalizedText rows) shown over the line's length,
  each for a share of it proportional to its characters: `{sounds, texts}` (`texts`: `{text_id, start, end}`).
  """
  def voiced(scene_sound, lines, start \\ 1_000) do
    {timed, _} =
      Enum.map_reduce(lines, start, fn {ve, length, subtitles}, at ->
        total = subtitles |> Enum.map(&elem(&1, 1)) |> Enum.sum() |> max(1)

        {texts, _} =
          Enum.map_reduce(subtitles, at, fn {text, chars}, from ->
            to = from + div(length * chars, total)
            {{text, from, to}, to}
          end)

        {{{ve, at}, texts}, at + length + @gap}
      end)

    {[{scene_sound, 0} | Enum.map(timed, &elem(&1, 0))], Enum.flat_map(timed, &elem(&1, 1))}
  end

  defp subtitles(c, texts), do: Enum.reduce(texts, c, fn {id, from, to}, c -> add_text(c, id, from, to) end)

  @doc """
  Subtitles that carry their own voice (LocalizedText rows whose soundEventId is the line: a cinematic subtitle plays
  its text's voice), one voiced line after the other from `start`: `[{length_ms, [{text_id, characters}]}]` ->
  `{text_id, start, end}`, each text over a share of its line proportional to its characters.
  """
  def spoken(lines, start \\ 1_000) do
    {texts, _} =
      Enum.flat_map_reduce(lines, start, fn {length, subtitles}, at ->
        total = subtitles |> Enum.map(&elem(&1, 1)) |> Enum.sum() |> max(1)

        {texts, _} =
          Enum.map_reduce(subtitles, at, fn {text, chars}, from ->
            to = from + div(length * chars, total)
            {{text, from, to}, to}
          end)

        {texts, at + length + @gap}
      end)

    texts
  end

  @doc """
  The scene sound at 0, then the voiced lines (`{visual_effect_id, length_ms}`) one after the other from
  `start` ms: `{visual_effect_id, delay_ms}` pairs.
  """
  def sequence(scene_sound, lines, start \\ 1_000) do
    {timed, _} =
      Enum.map_reduce(lines, start, fn {ve, length}, at -> {{ve, at}, at + length + @gap} end)

    [{scene_sound, 0} | timed]
  end
end
