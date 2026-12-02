defmodule BezgelorProtocol.Packets.World.ClientEntityCommand do
  @moduledoc """
  ClientEntityCommand (0x0637): the client's movement packet.

  Layout (NexusForever `ClientEntityCommand.Read`): Time uint32, CommandCount
  uint32, then per command a 5-bit EntityCommand id followed by its model. Commands
  are bit-packed back to back, so reaching a later command means decoding every
  earlier one. Model layouts follow NexusForever's `Set*Command.Read` methods.

  Commands whose layout isn't implemented here stop parsing; everything decoded
  before that point is still returned (`complete: false`).
  """

  alias BezgelorProtocol.PacketReader

  @set_time 0
  @set_platform 1
  @set_position 2
  @set_position_keys 3
  @set_velocity 8
  @set_velocity_keys 9
  @set_velocity_defaults 10
  @set_move 11
  @set_move_keys 12
  @set_move_defaults 13
  @set_rotation 14
  @set_rotation_keys 15
  @set_rotation_face_unit 18
  @set_rotation_face_position 19
  @set_rotation_defaults 21
  @set_scale 22
  @set_state 24
  @set_state_keys 25
  @set_state_default 26
  @set_mode 27
  @set_mode_default 29

  @type command ::
          {:set_position, {float(), float(), float()}}
          | {:set_rotation, {float(), float(), float()}}
          | {:set_rotation_face_unit, non_neg_integer()}
          | {:set_rotation_face_position, {float(), float(), float()}}
          | {:set_platform, non_neg_integer()}
          | {:other, non_neg_integer()}

  @type t :: %__MODULE__{
          time: non_neg_integer(),
          command_count: non_neg_integer(),
          commands: [command()],
          complete: boolean()
        }

  defstruct time: 0, command_count: 0, commands: [], complete: true

  @doc "Parse a ClientEntityCommand payload."
  @spec read(binary()) :: {:ok, t()} | {:error, term()}
  def read(payload) when is_binary(payload) do
    reader = PacketReader.new(payload)

    with {:ok, time, reader} <- PacketReader.read_uint32(reader),
         {:ok, count, reader} <- PacketReader.read_uint32(reader) do
      {commands, complete} = read_commands(reader, count, [])
      {:ok, %__MODULE__{time: time, command_count: count, commands: commands, complete: complete}}
    end
  end

  @doc "Last position in the packet, if any."
  @spec position(t()) :: {float(), float(), float()} | nil
  def position(%__MODULE__{commands: commands}), do: last(commands, :set_position)

  @doc """
  The unit the client says the player stands on (SetPlatform), or nil when the packet has no
  SetPlatform. 0 is "none": the positions that follow are the world's again; any other unit
  makes them relative to it.
  """
  @spec platform(t()) :: non_neg_integer() | nil
  def platform(%__MODULE__{commands: commands}), do: last(commands, :set_platform)

  @doc "Last rotation in the packet, if any."
  @spec rotation(t()) :: {float(), float(), float()} | nil
  def rotation(%__MODULE__{commands: commands}), do: last(commands, :set_rotation)

  @doc """
  The packet's last facing command: `{:rotation, {yaw, pitch, roll}}` (SetRotation),
  `{:face_unit, unit_id}` (SetRotationFaceUnit) or `{:face_position, {x, y, z}}`
  (SetRotationFacePosition), or nil. They are one group on the client (its command
  queue keeps the latest of the group, WildStar64.exe 0x140799e80 with the group
  table at 0x140b50f70), so the last one is the facing that holds.
  """
  @spec facing(t()) ::
          {:rotation, {float(), float(), float()}}
          | {:face_unit, non_neg_integer()}
          | {:face_position, {float(), float(), float()}}
          | nil
  def facing(%__MODULE__{commands: commands}) do
    Enum.reduce(commands, nil, fn
      {:set_rotation, r}, _ -> {:rotation, r}
      {:set_rotation_face_unit, id}, _ -> {:face_unit, id}
      {:set_rotation_face_position, p}, _ -> {:face_position, p}
      _, acc -> acc
    end)
  end

  defp last(commands, tag) do
    Enum.reduce(commands, nil, fn
      {^tag, value}, _ -> value
      _, acc -> acc
    end)
  end

  defp read_commands(_reader, 0, acc), do: {Enum.reverse(acc), true}

  defp read_commands(reader, remaining, acc) do
    with {:ok, id, reader} <- PacketReader.read_bits(reader, 5),
         {:ok, command, reader} <- read_model(id, reader) do
      read_commands(reader, remaining - 1, [command | acc])
    else
      _ -> {Enum.reverse(acc), false}
    end
  end

  defp read_model(@set_position, r) do
    with {:ok, v, r} <- read_vector3(r), {:ok, _blend, r} <- PacketReader.read_bit(r) do
      {:ok, {:set_position, v}, r}
    end
  end

  defp read_model(@set_rotation, r) do
    with {:ok, v, r} <- read_vector3(r), {:ok, _blend, r} <- PacketReader.read_bit(r) do
      {:ok, {:set_rotation, v}, r}
    end
  end

  # SetRotationFaceUnit: UnitId uint32, Blend bit.
  defp read_model(@set_rotation_face_unit, r) do
    with {:ok, id, r} <- PacketReader.read_uint32(r),
         {:ok, _blend, r} <- PacketReader.read_bit(r) do
      {:ok, {:set_rotation_face_unit, id}, r}
    end
  end

  # SetRotationFacePosition: Position Vector3, Blend bit.
  defp read_model(@set_rotation_face_position, r) do
    with {:ok, v, r} <- read_vector3(r), {:ok, _blend, r} <- PacketReader.read_bit(r) do
      {:ok, {:set_rotation_face_position, v}, r}
    end
  end

  # SetPlatform: UnitId uint32 (NexusForever SetPlatformCommand).
  defp read_model(@set_platform, r) do
    with {:ok, id, r} <- PacketReader.read_uint32(r), do: {:ok, {:set_platform, id}, r}
  end

  # Fixed-size models: {id, bits}
  defp read_model(id, r) when id in [@set_time, @set_state, @set_mode],
    do: skip(id, r, 32)

  defp read_model(id, r) when id in [@set_velocity, @set_move], do: skip(id, r, 48 + 1)
  defp read_model(@set_scale, r), do: skip(@set_scale, r, 16 + 1)

  defp read_model(id, r)
       when id in [
              @set_velocity_defaults,
              @set_move_defaults,
              @set_rotation_defaults,
              @set_state_default,
              @set_mode_default
            ],
       do: skip(id, r, 1)

  # Keyframe models: count(10), times[count](32), values[count], type(2), offset(32), blend(1)
  defp read_model(id, r) when id in [@set_position_keys, @set_rotation_keys],
    do: skip_keys(id, r, 96)

  defp read_model(id, r) when id in [@set_velocity_keys, @set_move_keys], do: skip_keys(id, r, 48)

  # SetStateKeys: count(8), times[count](32), states[count](32), offset(32)
  defp read_model(@set_state_keys, r) do
    with {:ok, count, r} <- PacketReader.read_bits(r, 8),
         {:ok, r} <- skip_bits(r, count * 64 + 32) do
      {:ok, {:other, @set_state_keys}, r}
    end
  end

  defp read_model(_id, _r), do: {:error, :unsupported_command}

  defp skip_keys(id, r, value_bits) do
    with {:ok, count, r} <- PacketReader.read_bits(r, 10),
         {:ok, r} <- skip_bits(r, count * (32 + value_bits) + 2 + 32 + 1) do
      {:ok, {:other, id}, r}
    end
  end

  defp skip(id, r, bits) do
    with {:ok, r} <- skip_bits(r, bits), do: {:ok, {:other, id}, r}
  end

  defp skip_bits(r, 0), do: {:ok, r}

  defp skip_bits(r, bits) do
    chunk = min(bits, 32)

    with {:ok, _, r} <- PacketReader.read_bits(r, chunk), do: skip_bits(r, bits - chunk)
  end

  defp read_vector3(r) do
    with {:ok, x, r} <- PacketReader.read_float32(r),
         {:ok, y, r} <- PacketReader.read_float32(r),
         {:ok, z, r} <- PacketReader.read_float32(r) do
      {:ok, {x, y, z}, r}
    end
  end
end
