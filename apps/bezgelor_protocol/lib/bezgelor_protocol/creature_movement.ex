defmodule BezgelorProtocol.CreatureMovement do
  @moduledoc """
  ServerEntityCommand payloads for server-driven creature movement, shared by
  the creature AI broadcasts and the view sync that sends a creature's current
  movement to a player who has just come into range.

  ## State flags

  The client keeps a server-controlled unit on the ground only while its state
  has bit `0x100` (set by the client itself for Walk mode under SetStateDefault).
  With an explicit state lacking it, the unit is drawn at its raw position and
  floats wherever that is above the terrain (client movement tick 0x1405b5070).
  So moving creatures get `Move | 0x100`, and resting creatures SetStateDefault.
  """

  alias BezgelorCore.Spline
  alias BezgelorProtocol.Packets.World.ServerEntityCommand
  alias BezgelorProtocol.PacketWriter

  # NexusForever StateFlags: Move = 0x02, Unknown100 = 0x100 (on the ground)
  @state_move_on_ground 0x0102
  # Move without the Walk bit, as a lift's trip (BezgelorWorld.Zone.Lifts).
  @state_move 0x0002
  # ModeType.Walk
  @mode_walk 0

  @doc "Commands for walking a linear path (wander, waypoint patrols)."
  @spec path_commands([{float(), float(), float()}], float()) :: [map()]
  def path_commands(path, speed) do
    [
      %{type: :set_state, state: @state_move_on_ground},
      %{type: :set_move_defaults, blend: false},
      # Auto-face along the path
      %{type: :set_rotation_defaults, blend: false},
      %{
        type: :set_position_path,
        positions: path,
        speed: speed,
        spline_type: :linear,
        spline_mode: :one_shot,
        offset: 0,
        blend: true
      }
    ]
  end

  @doc """
  The rotation a unit has at the end of `path_commands/2`'s path, walked from `from`: the client
  faces it along the path (SetRotationDefaults), so it ends facing its last leg, the client's yaw
  `atan2(-dx, -dz)`. Pitch and roll are kept; with no leg (an empty path, or one that ends where
  it starts) `rotation` stays.
  """
  @spec path_end_rotation(
          [{number(), number(), number()}],
          {number(), number(), number()},
          tuple()
        ) ::
          tuple()
  def path_end_rotation(path, from, rotation) do
    case Enum.take([from | path], -2) do
      [{ax, _, az}, {bx, _, bz}] when ax != bx or az != bz ->
        {_yaw, pitch, roll} = rotation
        {:math.atan2(-(bx - ax), -(bz - az)), pitch, roll}

      _ ->
        rotation
    end
  end

  @doc """
  Commands for following a client table spline from time parameter `t`
  (NexusForever SplineAI: SetMode(Walk) + LaunchSpline). The client animates the
  whole spline, including mode, pauses and Catmull-Rom curves, by itself.
  """
  @spec spline_commands(Spline.t(), float()) :: [map()]
  def spline_commands(%Spline{} = spline, t) do
    [
      %{type: :set_mode, mode: @mode_walk},
      %{type: :set_state, state: @state_move_on_ground},
      %{type: :set_move_defaults, blend: false},
      %{type: :set_rotation_defaults, blend: false},
      %{
        type: :set_position_spline,
        spline_id: spline.spline_id,
        speed: spline.speed,
        position: t,
        mode: spline.mode,
        offset: 0,
        blend: false,
        is_continuing: false,
        adjust_speed_to_length: true
      }
    ]
  end

  @doc """
  Commands that put a platform on its client table spline `elapsed_ms` after it started: the client
  carries on along it by itself. The explicit state is Move without the Walk bit (as a lift's trip),
  so the unit is not lowered onto the terrain. The time parameter is taken within the mode's period,
  so it stays small however long the zone has run.
  """
  @spec platform_commands(Spline.t(), number()) :: [map()]
  def platform_commands(%Spline{} = spline, elapsed_ms) do
    t = Spline.t_at(spline, elapsed_ms)

    t =
      case period(spline.mode) do
        nil -> t
        period -> t - Float.floor(t / period) * period
      end

    [
      %{type: :set_state, state: @state_move},
      %{type: :set_move_defaults, blend: false},
      %{
        type: :set_position_spline,
        spline_id: spline.spline_id,
        speed: spline.speed,
        position: t,
        mode: spline.mode,
        offset: 0,
        blend: false,
        is_continuing: false,
        adjust_speed_to_length: true
      }
    ]
  end

  # How much of the time parameter one cycle of a looping spline mode takes (BezgelorCore.Spline).
  defp period(mode) when mode in [1, 4, 6, 7], do: 2.0
  defp period(mode) when mode in [2, 5], do: 1.0
  defp period(_mode), do: nil

  @doc """
  Turn a creature to face `rotation` (`{yaw, pitch, roll}`, what it was spawned
  with): for a creature that has been fighting (the client otherwise keeps it
  facing the last unit it turned to) or has just respawned.
  """
  @spec face_commands({float(), float(), float()}, boolean()) :: [map()]
  def face_commands({_, _, _} = rotation, blend \\ true),
    do: [%{type: :set_rotation, rotation: rotation, blend: blend}]

  @doc "Commands that stop a creature where it is (e.g. a patrol interrupted by combat)."
  @spec stop_commands({float(), float(), float()}) :: [map()]
  def stop_commands(position) do
    [
      %{type: :set_state_default},
      %{type: :set_move_defaults, blend: false},
      %{type: :set_position, position: position, blend: true}
    ]
  end

  @doc """
  Like `encode/2` but not server controlled: for a player's own unit, whose
  movement its client keeps (a ForcedMove such as Gate's blink).
  """
  @spec encode_unit_command(non_neg_integer(), [map()]) :: binary()
  def encode_unit_command(guid, commands) do
    packet = %ServerEntityCommand{
      guid: guid,
      time: BezgelorCore.EntityClock.now(),
      time_reset: false,
      server_controlled: false,
      commands: commands
    }

    {:ok, writer} = ServerEntityCommand.write(packet, PacketWriter.new())
    PacketWriter.to_binary(writer)
  end

  @doc "Serialize commands into a ServerEntityCommand payload for `guid`."
  @spec encode(non_neg_integer(), [map()]) :: binary()
  def encode(guid, commands) do
    packet = %ServerEntityCommand{
      guid: guid,
      time: BezgelorCore.EntityClock.now(),
      time_reset: false,
      server_controlled: true,
      commands: commands
    }

    {:ok, writer} = ServerEntityCommand.write(packet, PacketWriter.new())
    PacketWriter.to_binary(writer)
  end
end
