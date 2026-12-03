defmodule BezgelorProtocol.HeldCallsTest do
  @moduledoc """
  Communicator calls after an in-world teleport wait for the client's zone report
  (`BezgelorProtocol.HeldCalls`; players' reports 297, 403, 517, 518: "Automated Repairs" never offered).
  """
  use ExUnit.Case, async: true

  alias BezgelorProtocol.HeldCalls

  @moduletag :no_client_data

  @call {:server_communicator_message, <<0x24, 0x8A>>}
  @other {:server_chat, <<1, 2, 3>>}

  defp hold(session, {opcode, payload}, now), do: HeldCalls.hold(session, opcode, payload, now)

  test "without a teleport nothing is held" do
    assert hold(%{zone_id: 1310}, @call, 0) == :send
    refute HeldCalls.holding?(%{}, 0)
  end

  test "after a teleport calls are held, in order, and only calls" do
    session = HeldCalls.start(%{zone_id: 1310}, 1_000)
    assert HeldCalls.holding?(session, 1_000)
    assert hold(session, @other, 1_001) == :send

    assert {:hold, session, true} = hold(session, @call, 1_001)
    second = {:server_communicator_message, <<0x25, 0x8A>>}
    assert {:hold, session, false} = hold(session, second, 1_002)

    assert {[@call, ^second], released} = HeldCalls.zone_reported(session, 1310)
    refute HeldCalls.holding?(released, 1_003)
    assert hold(released, @call, 1_003) == :send
  end

  test "a report of another zone than the session's (the zone it left, ignored by the server) keeps them" do
    session = HeldCalls.start(%{zone_id: 1310}, 0)
    {:hold, session, true} = hold(session, @call, 1)
    assert {[], ^session} = HeldCalls.zone_reported(session, 2601)
    assert {[], ^session} = HeldCalls.zone_reported(session, 0)
    assert {[@call], _} = HeldCalls.zone_reported(session, 1310)
  end

  test "a report with nothing held ends the hold" do
    session = HeldCalls.start(%{zone_id: 1310}, 0)
    assert {[], released} = HeldCalls.zone_reported(session, 1310)
    refute Map.has_key?(released, :calls_held_until)
  end

  test "the hold runs out after hold_ms: calls are sent and the timer releases the held ones" do
    ms = HeldCalls.hold_ms()
    session = HeldCalls.start(%{zone_id: 1310}, 0)
    {:hold, session, true} = hold(session, @call, 1)

    assert {:later, left} = HeldCalls.timer(session, 10)
    assert left == ms - 10

    assert hold(session, @call, ms) == :send
    assert {[@call], released} = HeldCalls.timer(session, ms)
    assert released == %{zone_id: 1310}
  end

  test "a second teleport extends the hold the timer sees" do
    session = HeldCalls.start(%{zone_id: 1310}, 0)
    {:hold, session, true} = hold(session, @call, 1)
    session = HeldCalls.start(session, 3_000)
    assert {:later, _} = HeldCalls.timer(session, HeldCalls.hold_ms())
  end
end
