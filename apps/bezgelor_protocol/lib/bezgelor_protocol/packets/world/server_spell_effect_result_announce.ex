defmodule BezgelorProtocol.Packets.World.ServerSpellEffectResultAnnounce do
  @moduledoc """
  ServerSpellEffectResultAnnounce (0x07F8): what an effect did to a unit after
  its cast went off (a damage-over-time tick), for the client's floating
  numbers and combat log.

  `server_unique_id` uint32 (the cast), `spell4_effect_id` 19 bits, `target_id`
  uint32, then a count (8 bits) of SpellEffectResult
  (`BezgelorProtocol.Packets.World.SpellTargetInfo`), bit-packed.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.SpellTargetInfo

  defstruct server_unique_id: 0, spell4_effect_id: 0, target_id: 0, results: []

  @impl true
  def opcode, do: :server_spell_effect_result_announce

  @impl true
  def write(%__MODULE__{} = p, writer) do
    writer =
      writer
      |> PacketWriter.write_uint32(p.server_unique_id)
      |> PacketWriter.write_bits(p.spell4_effect_id, 19)
      |> PacketWriter.write_uint32(p.target_id)
      |> PacketWriter.write_bits(length(p.results), 8)

    {:ok, Enum.reduce(p.results, writer, &SpellTargetInfo.write_effect_result(&2, &1))}
  end
end
