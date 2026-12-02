defmodule BezgelorProtocol.Packets.World.ClientResurrectAccept do
  @moduledoc """
  ClientResurrectAccept (0x015A): the dead player picked a resurrection option
  (NexusForever `ClientResurrectAccept`).

  `unit_id` uint32, `rez_type` 7 bits (ResurrectionType: WakeHere 0x01, Holocrypt 0x02,
  SpellCasterLocation 0x04, ExitInstance 0x20, WakeHereService 0x40), then `rez_data` uint32
  (not named in the client; the Lua `Unit:Resurrect` second argument, 0 in the shipped addons).

  The client's pack (WildStar64.exe, Msg_015a_ClientResurrectAccept_pack; size 0x47 = 71 bits)
  writes 32, 7 and 32 bits. Reading the type as 32 bits folds the data into it whenever the data
  is not 0, so a resurrection that carries data (a Medic's or Esper's, type 0x04) fails.
  """
  @behaviour BezgelorProtocol.Packet.Readable

  alias BezgelorProtocol.PacketReader

  defstruct unit_id: 0, rez_type: 0, rez_data: 0

  @impl true
  def opcode, do: :client_resurrect_accept

  @impl true
  def read(reader) do
    with {:ok, unit_id, reader} <- PacketReader.read_uint32(reader),
         {:ok, rez_type, reader} <- PacketReader.read_bits(reader, 7),
         {:ok, rez_data, reader} <- PacketReader.read_bits(reader, 32) do
      {:ok, %__MODULE__{unit_id: unit_id, rez_type: rez_type, rez_data: rez_data}, reader}
    end
  end
end
