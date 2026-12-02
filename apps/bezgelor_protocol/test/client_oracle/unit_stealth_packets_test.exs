defmodule BezgelorProtocol.ClientOracle.UnitStealthPacketsTest do
  @moduledoc "ServerUnitStealth (0x08F5) against the client's own unpack function (0x14007c340)."
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.ClientOracle
  alias BezgelorProtocol.Packets.World.ServerUnitStealth

  test "a unit id and one bit, read whole by the client" do
    for stealthed <- [true, false] do
      payload =
        ClientOracle.encode(ServerUnitStealth, %ServerUnitStealth{unit_id: 0x2000_000A, stealthed: stealthed})

      assert byte_size(payload) == 5
      assert {:ok, %{consumed_bits: 33}} = ClientOracle.unpack(:server_unit_stealth, payload)
      assert :ok = ClientOracle.accepts?(:server_unit_stealth, payload)
      assert {:error, _} = ClientOracle.accepts?(:server_unit_stealth, binary_part(payload, 0, 4))
    end
  end

  test "the layout is the unit id then the flag in the lowest bit" do
    payload = ClientOracle.encode(ServerUnitStealth, %ServerUnitStealth{unit_id: 7, stealthed: true})
    assert payload == <<7, 0, 0, 0, 1>>
  end
end
