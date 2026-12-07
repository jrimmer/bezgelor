defmodule BezgelorProtocol.Packets.World.ServerElderPoints do
  @moduledoc """
  ServerElderPoints (0x01A4): a level-50 player earned Elder Points (the experience of the level cap).

  Five uint32 (20 bytes), read from the retail sessions of level-50 characters against the ServerExperienceGained
  sent with each:

  ```
  gained           : uint32 - Elder Points earned now, bonuses included
  gauge            : uint32 - points toward the next Elder Gem (75 000 make one; 63 062 + 20 968 = 9 030 after a gem)
  total            : uint32 - points earned in all (grows by `gained` every time)
  rest_bonus       : uint32 - the rested part, the same as ServerExperienceGained's rest bonus sent with it
  signature_bonus  : uint32 - the signature (subscriber) part, 0 here: no subscriptions
  ```
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  @type t :: %__MODULE__{
          gained: non_neg_integer(),
          gauge: non_neg_integer(),
          total: non_neg_integer(),
          rest_bonus: non_neg_integer(),
          signature_bonus: non_neg_integer()
        }

  defstruct gained: 0, gauge: 0, total: 0, rest_bonus: 0, signature_bonus: 0

  @impl true
  def opcode, do: :server_elder_points

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_uint32(p.gained)
     |> PacketWriter.write_uint32(p.gauge)
     |> PacketWriter.write_uint32(p.total)
     |> PacketWriter.write_uint32(p.rest_bonus)
     |> PacketWriter.write_uint32(p.signature_bonus)}
  end
end
