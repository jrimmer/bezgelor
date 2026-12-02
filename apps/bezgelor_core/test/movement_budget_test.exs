defmodule BezgelorCore.MovementBudgetTest do
  use ExUnit.Case, async: true

  alias BezgelorCore.{MovementBudget, TokenBucket}

  @limits %{tolerance: 1.25, burst_s: 2.0, slack_m: 5.0}

  # A walk at `speed` for `seconds`, one move every `step_ms`.
  defp walk(state, from_ms, speed, seconds, step_ms, allowed) do
    steps = div(round(seconds * 1000), step_ms)

    Enum.reduce(1..steps, {state, 0}, fn i, {s, violations} ->
      case MovementBudget.check(
             s,
             speed * step_ms / 1000,
             from_ms + i * step_ms,
             allowed,
             @limits
           ) do
        {:ok, s} -> {s, violations}
        {:violation, s, _} -> {s, violations + 1}
      end
    end)
  end

  test "distance: horizontal and rise, a fall is free" do
    assert MovementBudget.distance({0, 0, 0}, {3, 0, 4}) == 5.0
    assert MovementBudget.distance({0, 10, 0}, {3, 0, 4}) == 5.0
    assert_in_delta MovementBudget.distance({0, 0, 0}, {0, 2, 0}), 2.0, 1.0e-9
  end

  test "running at the allowed speed never runs out" do
    state = MovementBudget.new(0, 10.0, @limits)
    assert {_, 0} = walk(state, 0, 10.0, 60, 125, 10.0)
  end

  test "twice the allowed speed runs out within a few seconds" do
    state = MovementBudget.new(0, 10.0, @limits)
    {_, violations} = walk(state, 0, 20.0, 10, 125, 10.0)
    assert violations > 40
  end

  test "a lag stall: a burst of moves with no server time between them passes" do
    state = MovementBudget.new(0, 10.0, @limits)
    {state, 0} = walk(state, 0, 10.0, 5, 125, 10.0)

    # 1.5 s with nothing, then the 12 moves of that time at once.
    burst_at = 5_000 + 1_500

    {_, violations} =
      Enum.reduce(1..12, {state, 0}, fn _, {s, v} ->
        case MovementBudget.check(s, 1.25, burst_at, 10.0, @limits) do
          {:ok, s} -> {s, v}
          {:violation, s, _} -> {s, v + 1}
        end
      end)

    assert violations == 0
  end

  test "standing still does not bank a teleport" do
    state = MovementBudget.new(0, 10.0, @limits)

    assert {:violation, state, details} =
             MovementBudget.check(state, 100.0, 60_000, 10.0, @limits)

    assert details.budget == MovementBudget.cap(10.0, @limits)
    assert state.budget == 0.0
    # The next normal move is judged afresh.
    assert {:ok, _} = MovementBudget.check(state, 1.25, 60_125, 10.0, @limits)
  end

  test "a sprint that just ended still pays for its metres; a credit passes a dash" do
    state = MovementBudget.new(0, 15.0, @limits)
    {state, 0} = walk(state, 0, 15.0, 3, 125, 15.0)
    assert {:ok, _} = MovementBudget.check(state, 15.0 * 0.125, 3_125, 10.0, @limits)

    state = MovementBudget.new(0, 10.0, @limits)

    {:ok, state} =
      MovementBudget.check(state, MovementBudget.cap(10.0, @limits), 0, 10.0, @limits)

    assert {:violation, _, _} = MovementBudget.check(state, 15.0, 100, 10.0, @limits)

    assert {:ok, _} =
             state
             |> MovementBudget.credit(15.0, @limits)
             |> MovementBudget.check(15.0, 100, 10.0, @limits)
  end

  test "credits do not stack: the budget holds at most the cap and one dash above it" do
    state = MovementBudget.new(0, 10.0, @limits)

    state =
      state
      |> MovementBudget.credit(15.0, @limits)
      |> MovementBudget.credit(15.0, @limits)
      |> MovementBudget.credit(15.0, @limits)

    assert_in_delta state.budget, MovementBudget.cap(10.0, @limits) + 15.0, 1.0e-9
  end

  test "token bucket: a burst, then the rate" do
    bucket = TokenBucket.new(0, 3)
    {:ok, bucket} = TokenBucket.take(bucket, 0, 2, 3)
    {:ok, bucket} = TokenBucket.take(bucket, 0, 2, 3)
    {:ok, bucket} = TokenBucket.take(bucket, 0, 2, 3)
    assert {:empty, bucket} = TokenBucket.take(bucket, 0, 2, 3)
    assert {:ok, bucket} = TokenBucket.take(bucket, 500, 2, 3)
    assert {:empty, _} = TokenBucket.take(bucket, 500, 2, 3)
  end
end
