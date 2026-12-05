defmodule BezgelorCore.AmbientEmotes do
  @moduledoc """
  When a creature plays an ambient emote, and which (pure).

  The first comes at a random point of the first gap, so creatures of a kind do not play at
  once; later ones come every `gap_ms`, 75-125 % of it. A time overdue by more than a gap
  (the creature slept, fought or was dead) is drawn again instead of played, so a camp does
  not emote in unison when a player returns. Designed (docs/design/designed-values.md).
  `rand` returns a float in [0, 1).
  """

  @type entry :: %{gap_ms: pos_integer(), emotes: [{pos_integer(), pos_integer()}]}

  @doc "`{:wait, next_at}` or `{:play, next_at}` for a creature whose next emote is at `next_at` (nil: none yet)."
  @spec step(integer() | nil, pos_integer(), integer(), (-> float())) :: {:wait | :play, integer()}
  def step(next_at, gap, now, rand \\ &:rand.uniform/0)

  def step(nil, gap, now, rand), do: {:wait, first(gap, now, rand)}
  def step(next_at, gap, now, rand) when now - next_at > gap, do: {:wait, first(gap, now, rand)}
  def step(next_at, gap, now, rand) when now >= next_at, do: {:play, now + round(gap * (0.75 + rand.() / 2))}
  def step(next_at, _gap, _now, _rand), do: {:wait, next_at}

  defp first(gap, now, rand), do: now + 1 + trunc(rand.() * gap)

  @doc "An emote of `entry`, picked by weight."
  @spec pick(entry(), (-> float())) :: pos_integer()
  def pick(%{emotes: [{first, _} | _] = emotes}, rand \\ &:rand.uniform/0) do
    roll = rand.() * (emotes |> Enum.map(&elem(&1, 1)) |> Enum.sum())

    Enum.reduce_while(emotes, roll, fn {emote, weight}, left ->
      if left < weight, do: {:halt, {:picked, emote}}, else: {:cont, left - weight}
    end)
    |> case do
      {:picked, emote} -> emote
      _rounding -> first
    end
  end
end
