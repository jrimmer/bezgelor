defmodule BezgelorProtocol.Handler.RandomRollHandlerTest do
  @moduledoc """
  `/roll`: reading ClientRandomRollRequest, the accepted ranges (the client's own refusals) and
  the bytes of ServerRandomRollResponse. Who receives the result is tested in the world
  application (`BezgelorWorld.RandomRollTest`); the client's own packer and parser check both
  messages in `client_oracle/random_roll_packets_test.exs`.
  """
  use ExUnit.Case, async: true

  @moduletag :no_client_data

  import Bitwise

  alias BezgelorProtocol.Handler.RandomRollHandler
  alias BezgelorProtocol.{PacketRegistry, PacketWriter}
  alias BezgelorProtocol.Packets.World.ServerRandomRollResponse

  # The client's request: identity (zero), min, max and a third uint32 (zero): 174 bits.
  defp request(min, max) do
    PacketWriter.new()
    |> PacketWriter.write_bits(0, 14)
    |> PacketWriter.write_bits(0, 64)
    |> PacketWriter.write_uint32_bits(min)
    |> PacketWriter.write_uint32_bits(max)
    |> PacketWriter.write_uint32_bits(0)
    |> PacketWriter.to_binary()
  end

  test "the message is handled" do
    assert PacketRegistry.lookup(:client_random_roll_request) == RandomRollHandler
  end

  test "min and max are read from the 174-bit request" do
    payload = request(1, 100)
    assert byte_size(payload) == 22
    assert RandomRollHandler.read(payload) == {:ok, 1, 100}
    assert RandomRollHandler.read(request(7, 1_000_000)) == {:ok, 7, 1_000_000}
    assert {:error, _} = RandomRollHandler.read(binary_part(payload, 0, 15))
  end

  test "a range includes both ends" do
    assert RandomRollHandler.roll(5, 5) == {:ok, 5}
    assert RandomRollHandler.roll(0, 0) == {:ok, 0}
    assert RandomRollHandler.roll(1_000_000, 1_000_000) == {:ok, 1_000_000}

    results = for _ <- 1..600, {:ok, n} = RandomRollHandler.roll(0, 3), uniq: true, do: n
    assert Enum.sort(results) == [0, 1, 2, 3]

    assert Enum.all?(1..200, fn _ ->
             {:ok, n} = RandomRollHandler.roll(0, 1_000_000)
             n in 0..1_000_000
           end)
  end

  test "the ranges the client refuses are refused" do
    assert RandomRollHandler.roll(6, 1) == :error
    assert RandomRollHandler.roll(0, 1_000_001) == :error
    assert RandomRollHandler.roll(1_000_001, 1_000_001) == :error
    assert RandomRollHandler.roll(0, 0xFFFF_FFFF) == :error
  end

  test "ServerRandomRollResponse: identity, min, max, result" do
    packet = %ServerRandomRollResponse{
      realm_id: 3,
      character_id: 42,
      min: 1,
      max: 100,
      result: 77
    }

    {:ok, writer} = ServerRandomRollResponse.write(packet, PacketWriter.new())

    # 14 + 64 + 3 x 32 = 174 bits, packed from the low bit up: the numbers start at bit 78.
    value = 3 ||| 42 <<< 14 ||| 1 <<< 78 ||| 100 <<< 110 ||| 77 <<< 142
    expected = <<value::little-176>>
    assert PacketWriter.to_binary(writer) == expected
  end
end
