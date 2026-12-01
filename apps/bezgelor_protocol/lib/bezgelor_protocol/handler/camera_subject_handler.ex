defmodule BezgelorProtocol.Handler.CameraSubjectHandler do
  @moduledoc """
  What a cinematic's camera follows, as the client reports it once the
  cinematic starts, by how the camera is attached (0 a position, 1 a unit,
  2 a spline):

    * ClientCinematicCameraSubjectPosVel (0x071D): a position and a velocity
      (3 floats each);
    * ClientCinematicCameraSubjectSpline (0x071E): a Spline2 id (u32), its mode
      (u32) and speed (float); the camera starts at the spline's first node;
    * ClientCinematicCameraSubjectUnit (0x071F): a unit id (u32); the camera is
      where the unit is (a world unit; a cinematic's own actors are the
      client's, the view stays put for them).

  Until the cinematic ends (ClientCinematicState Ended) the units sent to the
  player are those around the camera, not around the player, so the scene the
  camera films is populated (`BezgelorProtocol.CreatureView`).
  """
  @behaviour BezgelorProtocol.Handler

  @compile {:no_warn_undefined, [BezgelorWorld.Zone.Instance]}

  alias BezgelorProtocol.{CreatureView, PacketReader}

  @impl true
  def handle(<<unit_id::little-32>>, state) do
    case unit_position(state.session_data, unit_id) do
      {_, _, _} = position -> {:ok, CreatureView.maybe_sync(put_in(state.session_data[:camera_subject], position))}
      _ -> {:ok, state}
    end
  end

  def handle(payload, state) do
    case subject(PacketReader.new(payload), byte_size(payload)) do
      {_, _, _} = position ->
        state = put_in(state.session_data[:camera_subject], position)
        {:ok, CreatureView.maybe_sync(state)}

      _ ->
        {:ok, state}
    end
  end

  # 24 bytes: position and velocity; 12 bytes: spline, mode, speed.
  defp subject(r, 24) do
    with {:ok, x, r} <- PacketReader.read_float32(r),
         {:ok, y, r} <- PacketReader.read_float32(r),
         {:ok, z, _r} <- PacketReader.read_float32(r),
         do: {x, y, z}
  end

  defp subject(r, 12) do
    with {:ok, spline_id, _r} <- PacketReader.read_uint32(r),
         [%{position0: x, position1: y, position2: z} | _] <- BezgelorData.Store.get_spline_nodes(spline_id),
         do: {x / 1, y / 1, z / 1}
  end

  defp subject(_r, _size), do: nil

  defp unit_position(session, unit_id) do
    with world_id when is_integer(world_id) <- session[:world_id],
         {:ok, %{position: position}} <-
           BezgelorWorld.Zone.Instance.get_entity({world_id, session[:instance_id] || 1}, unit_id),
         do: position
  catch
    :exit, _ -> nil
  end
end
