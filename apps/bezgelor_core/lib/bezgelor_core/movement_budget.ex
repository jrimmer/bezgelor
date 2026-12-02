defmodule BezgelorCore.MovementBudget do
  @moduledoc """
  How far a unit may have moved: a distance budget that fills at the unit's
  allowed speed and drains by each move (a leaky bucket on distance, in server
  time).

  * The budget fills at `speed * tolerance` metres per second of server time
    since the last check, up to a cap of `speed * tolerance * burst_s + slack_m`.
    The speed of an interval is the higher of the speed at its start and now, so
    a sprint that just ended still pays for the metres run during it.
  * A move spends its distance. One longer than the budget is a violation; in
    either case the budget can't go below zero, so a client is never punished
    twice for one jump.
  * Packets held up by lag arrive together with little server time between
    them, but the budget kept filling while they were on the way: a stall of up
    to `burst_s` costs nothing. A unit that stands still and then jumps far
    finds the budget capped.
  * `credit/3` adds metres a known server-side event allows beyond the cap (a
    dash), up to one such dash above the cap at most.

  Pure: the caller keeps the state and passes the clock.
  """

  @type t :: %{budget: float(), at: integer(), speed: float()}
  @type limits :: %{
          required(:tolerance) => number(),
          required(:burst_s) => number(),
          required(:slack_m) => number()
        }

  @doc "A full budget at `now` (ms) for a unit moving at `speed` (m/s)."
  @spec new(integer(), number(), limits()) :: t()
  def new(now, speed, limits), do: %{budget: cap(speed, limits), at: now, speed: speed / 1}

  @doc """
  The distance a move from `from` to `to` counts for: horizontal, plus any rise
  (a fall is free: gravity, not the player, moves it down).
  """
  @spec distance({number(), number(), number()}, {number(), number(), number()}) :: float()
  def distance({fx, fy, fz}, {tx, ty, tz}) do
    rise = max(ty - fy, 0)
    :math.sqrt((tx - fx) * (tx - fx) + (tz - fz) * (tz - fz) + rise * rise)
  end

  @doc """
  Check a move of `distance` metres at `now` (ms) for a unit whose allowed
  speed is now `speed`: `{:ok, state}` or `{:violation, state, details}` with
  `%{distance, budget, speed, elapsed_ms}` (the budget it had, the speed it was
  allowed).
  """
  @spec check(t(), number(), integer(), number(), limits()) ::
          {:ok, t()} | {:violation, t(), map()}
  def check(state, distance, now, speed, limits) do
    elapsed = max(now - state.at, 0)
    fill_speed = max(state.speed, speed)

    budget =
      min(state.budget + fill_speed * limits.tolerance * elapsed / 1000, cap(fill_speed, limits))

    budget = max(budget, state.budget)
    next = %{state | at: now, speed: speed / 1}

    if distance <= budget do
      {:ok, %{next | budget: budget - distance}}
    else
      {:violation, %{next | budget: 0.0},
       %{
         distance: distance / 1,
         budget: budget,
         speed: fill_speed * limits.tolerance,
         elapsed_ms: elapsed
       }}
    end
  end

  @doc """
  Allow `metres` more than the budget holds (a dash the server knows of). The
  allowance does not stack: the budget goes no higher than the cap plus one such
  `metres`, so repeated credits add nothing beyond that.
  """
  @spec credit(t(), number(), limits()) :: t()
  def credit(state, metres, limits) do
    ceiling = max(cap(state.speed, limits) + metres, state.budget)
    %{state | budget: min(state.budget + metres, ceiling)}
  end

  @doc "The budget's cap for `speed`."
  @spec cap(number(), limits()) :: float()
  def cap(speed, limits), do: speed * limits.tolerance * limits.burst_s + limits.slack_m / 1
end
