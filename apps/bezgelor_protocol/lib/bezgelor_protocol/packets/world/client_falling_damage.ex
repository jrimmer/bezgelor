defmodule BezgelorProtocol.Packets.World.ClientFallingDamage do
  @moduledoc """
  ClientFallingDamage (0x00FB): the player landed from a fall that hurts. The client works the
  damage out itself and sends it as a fraction of the player's maximum health (a float32, above 0);
  the server takes that share of the health and logs it as falling damage (CombatLogFallingDamage).
  The client sends it right after its latest movement, so the server has the landing position.
  The name is ours.
  """
  @behaviour BezgelorProtocol.Packet.Readable

  alias BezgelorProtocol.PacketReader

  defstruct fraction: 0.0

  @impl true
  def opcode, do: :client_falling_damage

  @impl true
  def read(reader) do
    with {:ok, fraction, reader} <- PacketReader.read_float32(reader),
         do: {:ok, %__MODULE__{fraction: fraction}, reader}
  end
end
