defmodule BezgelorCore.FallTest do
  use ExUnit.Case, async: true
  @moduletag :no_client_data

  alias BezgelorCore.Fall

  defp flat(_x, _z), do: 0.0

  # Positions every 200 ms; returns the metres of each fall found.
  defp run(positions, ground \\ &flat/2, every_ms \\ 200) do
    positions
    |> Enum.with_index()
    |> Enum.reduce({nil, []}, fn {position, i}, {tracker, falls} ->
      {tracker, drop} = Fall.step(tracker, position, i * every_ms, ground)
      {tracker, if(drop, do: falls ++ [drop], else: falls)}
    end)
    |> elem(1)
  end

  # A free fall from `height` at 20 m/s^2, sampled every 200 ms, ending on 0.
  defp free_fall(height) do
    Stream.iterate(0, &(&1 + 1))
    |> Enum.reduce_while([], fn i, acc ->
      t = i * 0.2
      y = height - 10.0 * t * t

      if y > 0,
        do: {:cont, acc ++ [{0.0, y, 0.0}]},
        else: {:halt, acc ++ [{0.0, 0.0, 0.0}]}
    end)
  end

  test "a long fall onto the ground is found, once" do
    assert [drop] = run(free_fall(40.0))
    assert drop > 25 and drop <= 40
  end

  test "standing still after landing adds nothing" do
    assert [_] = run(free_fall(40.0) ++ List.duplicate({0.0, 0.0, 0.0}, 5))
  end

  test "running down a slope is no fall: the player never leaves the ground" do
    positions = for i <- 0..30, do: {i * 2.0, 100.0 - i * 2.5, 0.0}
    assert run(positions, fn x, _z -> 100.0 - x * 1.25 end) == []
  end

  test "stairs inside a building are walked, not fallen" do
    positions = for i <- 0..40, do: {i * 1.0, 40.0 - i * 1.0, 0.0}
    assert run(positions) == []
  end

  test "a teleport down is no fall" do
    assert run([{0.0, 80.0, 0.0}, {0.0, 80.0, 0.0}, {0.0, 0.0, 0.0}, {0.0, 0.0, 0.0}]) == []
    assert run([{0.0, 500.0, 0.0}, {0.0, 400.0, 0.0}, {0.0, 300.0, 0.0}, {0.0, 0.0, 0.0}]) == []
  end

  test "a flight is no fall" do
    positions = for i <- 0..10, do: {i * 20.0, 100.0 - i * 10.0, 0.0}
    assert run(positions) == []
  end

  test "a landing off the terrain (a floor, a bridge, water) costs nothing" do
    positions = Enum.map(free_fall(40.0), fn {x, y, z} -> {x, y + 20.0, z} end)
    assert run(positions) == []
  end

  test "without terrain nothing is a fall" do
    assert run(free_fall(40.0), fn _, _ -> nil end) == []
  end

  test "a gap in the positions ends the fall" do
    assert run(free_fall(40.0), &flat/2, 2_000) == []
  end

  test "damage: nothing for a short drop, a share beyond it, never the last point" do
    assert Fall.damage(15.0, 1000, 1000) == 0
    assert Fall.damage(25.0, 1000, 1000) == 250
    assert Fall.damage(1000.0, 1000, 1000) == 900
    assert Fall.damage(1000.0, 50, 1000) == 49
    assert Fall.damage(1000.0, 1, 1000) == 0
  end
end
