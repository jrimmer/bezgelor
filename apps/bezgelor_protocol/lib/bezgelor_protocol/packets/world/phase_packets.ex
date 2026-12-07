defmodule BezgelorProtocol.Packets.World.ServerPhaseVisibilityWorldLocation do
  @moduledoc """
  ServerPhaseVisibilityWorldLocation (0x0171): the player's phase masks, two uint32:

    * `phases_in` - the phases the player is in (where others see it);
    * `phases_visible` - the phases the player sees.

  A unit is seen when its own masks and the player's meet (`in` of one against `visible` of the
  other); the player itself is hidden while its two masks share no bit. Phase 1 (bit 0) is the
  common phase. A ChangePhase spell effect (34) sets both (`dataBits00` in, `dataBits01` visible),
  and prerequisite 24 tests a bit of `phases_visible`.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct phases_in: 1, phases_visible: 1

  @impl true
  def opcode, do: :server_phase_visibility_world_location

  @impl true
  def write(%__MODULE__{phases_in: phases_in, phases_visible: visible}, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(phases_in, 32)
     |> PacketWriter.write_bits(visible, 32)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerPlaneVisibility do
  @moduledoc """
  ServerPlaneVisibilitySpellSlingerVoid (0x0172): the plane twin of the phase masks, two 8-bit
  masks (`planes_in`, `planes_visible`), kept beside the phase masks.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct planes_in: 0, planes_visible: 0

  @impl true
  def opcode, do: :server_plane_visibility_spell_slinger_void

  @impl true
  def write(%__MODULE__{planes_in: planes_in, planes_visible: visible}, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(planes_in, 8)
     |> PacketWriter.write_bits(visible, 8)}
  end
end
