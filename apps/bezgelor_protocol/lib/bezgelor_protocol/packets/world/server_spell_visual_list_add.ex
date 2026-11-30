defmodule BezgelorProtocol.Packets.World.ServerSpellVisualListAdd do
  @moduledoc """
  ServerSpellVisualListAdd (0x0261): visual effects put on units, as a list.
  A creature's lasting effects follow its ServerEntityCreate
  (`BezgelorData.CreatureVisualEffects`).

  `count` uint32, then for each effect, bit-packed: `effect_id` uint32 (unique
  for the effect), `unit_id` uint32, `visual_effect_id` 17 bits (VisualEffect),
  two 17-bit fields (0), a uint32 (0) and a position (three float32, 0 on the
  unit).
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct effects: []

  @impl true
  def opcode, do: :server_spell_visual_list_add

  @impl true
  def write(%__MODULE__{effects: effects}, writer) do
    writer = PacketWriter.write_uint32_bits(writer, length(effects))

    writer =
      Enum.reduce(effects, writer, fn effect, w ->
        {x, y, z} = Map.get(effect, :position, {0.0, 0.0, 0.0})

        w
        |> PacketWriter.write_uint32_bits(effect.effect_id)
        |> PacketWriter.write_uint32_bits(effect.unit_id)
        |> PacketWriter.write_bits(effect.visual_effect_id, 17)
        |> PacketWriter.write_bits(0, 17)
        |> PacketWriter.write_bits(0, 17)
        |> PacketWriter.write_uint32_bits(0)
        |> PacketWriter.write_float32_bits(x)
        |> PacketWriter.write_float32_bits(y)
        |> PacketWriter.write_float32_bits(z)
      end)

    {:ok, writer}
  end
end
