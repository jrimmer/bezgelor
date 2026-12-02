defmodule BezgelorProtocol.ClientOracle.RandomRollPacketsTest do
  @moduledoc """
  `/roll` against the client itself. ClientRandomRollRequest (0x071B): the client's packer turns
  its 32-byte struct into 174 bits that our reader takes. ServerRandomRollResponse (0x071C): the
  client's parser takes all 174 bits, puts the identity, min, max and result where its handler
  reads them (struct +0, +8, +0x10, +0x14, +0x18), and refuses a message cut short.
  """
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.ClientOracle
  alias BezgelorProtocol.Handler.RandomRollHandler
  alias BezgelorProtocol.Packets.World.ServerRandomRollResponse

  test "the client's request is read" do
    for {min, max} <- [{1, 100}, {1, 6}, {0, 0}, {5, 1_000_000}] do
      # Identity (realm id, character id at +8; both zero from /roll), min +0x10, max +0x14, +0x18.
      struct =
        <<0::little-64, 0::little-64, min::little-32, max::little-32, 0::little-32, 0::little-32>>

      assert {:ok, payload, 174} = ClientOracle.pack(:client_random_roll_request, struct)
      assert RandomRollHandler.read(payload) == {:ok, min, max}
    end
  end

  test "the client reads the response" do
    for {realm, character, min, max, result} <- [
          {1, 42, 1, 100, 77},
          {0x3FFF, 0x0102_0304_0506_0708, 0, 1_000_000, 1_000_000},
          {7, 9, 5, 5, 5}
        ] do
      packet = %ServerRandomRollResponse{
        realm_id: realm,
        character_id: character,
        min: min,
        max: max,
        result: result
      }

      payload = ClientOracle.encode(ServerRandomRollResponse, packet)
      assert byte_size(payload) == 22

      assert :ok = ClientOracle.accepts?(:server_random_roll_response, payload)

      assert {:error, _} =
               ClientOracle.accepts?(:server_random_roll_response, binary_part(payload, 0, 21))

      assert {:ok, %{consumed_bits: 174, struct: struct}} =
               ClientOracle.unpack(:server_random_roll_response, payload)

      assert <<got_realm::little-16, _::binary-size(6), got_character::little-64,
               got_min::little-32, got_max::little-32, got_result::little-32, _::binary>> =
               Base.decode16!(struct, case: :mixed)

      assert {got_realm, got_character, got_min, got_max, got_result} ==
               {realm, character, min, max, result}
    end
  end
end
