defmodule BezgelorProtocol.Packets.World.ServerPetStanceChanged do
  @moduledoc """
  ServerPetStanceChanged (0x068F): a class pet's stance (Lua event PetStanceChanged). Retail: the pet's
  unit id (uint32) and the stance as a wire bit (5 bits; Assist 1, Stay 2, Passive 4, Defensive 8,
  Aggressive 16), 5 bytes: `91 66 05 00 01` for pet 353937 in Assist.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct pet_unit_id: 0, stance: 1

  @impl true
  def opcode, do: :server_pet_stance_changed

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok, writer |> PacketWriter.write_bits(p.pet_unit_id, 32) |> PacketWriter.write_bits(p.stance, 5)}
  end
end
