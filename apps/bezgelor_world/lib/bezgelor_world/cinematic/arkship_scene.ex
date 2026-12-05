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
  The scene sound at 0, then the voiced lines (`{visual_effect_id, length_ms}`) one after the other from
  `start` ms: `{visual_effect_id, delay_ms}` pairs.
  """
  def sequence(scene_sound, lines, start \\ 1_000) do
    {timed, _} =
      Enum.map_reduce(lines, start, fn {ve, length}, at -> {{ve, at}, at + length + @gap} end)

    [{scene_sound, 0} | timed]
  end
end
