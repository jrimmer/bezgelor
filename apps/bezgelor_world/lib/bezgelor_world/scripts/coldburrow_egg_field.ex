defmodule BezgelorWorld.Scripts.ColdburrowEggField do
  @moduledoc """
  The Xenobite egg field of Coldburrow Cavern (Northern Wilds, world 426): a mossy slope covered in
  Xenobite Eggs (Creature2 12836), the eggs of "Xenobite Egg Smasher" (challenge 107), where the capture
  has none. A retail recording (Sebastian, 2026-12-11; video https://www.youtube.com/watch?v=QScgJtxNp0M,
  recorded late 2018) shows some twenty eggs on it; Sebastian stood at the middle of the moss on our
  server at (5038.50, -715.15, -5756.88). The Jabbithole archive saw a Xenobite Egg there (5036.5-5037.5,
  -715.5, -5756.5..-5757.5).

  The script lays `spots/0` at load: two rings round that middle (four eggs at 2.5 m, eight at 5 m), at
  the height Sebastian stood at (designed: no data gives the moss's slope; a ring kept within 5 m keeps
  an egg near the ground). A smashed egg (`BezgelorWorld.Scripts.ColdburrowXenobiteEggs`) comes back at
  its spot after `back_ms/0` (300 s, the captured eggs' respawn time), as a captured egg does.
  """
  use BezgelorWorld.Script, map: [426]

  @egg 12_836
  @middle {5038.5, -715.15, -5756.88}
  @back_ms 300_000
  @rings [{2.5, 4, 0.0}, {5.0, 8, :math.pi() / 8}]

  @doc "Where the eggs lie."
  def spots do
    {mx, y, mz} = @middle

    for {r, n, offset} <- @rings, k <- 0..(n - 1) do
      a = offset + 2 * :math.pi() * k / n
      {Float.round(mx + r * :math.cos(a), 2), y, Float.round(mz + r * :math.sin(a), 2)}
    end
  end

  @doc "How long a smashed egg of the field stays gone (ms)."
  def back_ms, do: @back_ms

  @impl true
  def on_load(_ctx) do
    {for({spot, i} <- Enum.with_index(spots()), do: lay(spot, i)), %{}}
  end

  @impl true
  def on_unit_death(%{type: :creature, creature_id: @egg, position: pos}, _killer, _ctx) do
    case Enum.find_index(spots(), &(dist(&1, pos) < 0.5)) do
      nil -> :ok
      i -> [{:despawn, {:spawned, {:egg, i}}}, {:timer, {:back, i}, @back_ms}]
    end
  end

  def on_unit_death(_unit, _killer, _ctx), do: :ok

  @impl true
  def on_timer({:back, i}, _data, _ctx), do: [lay(Enum.at(spots(), i), i)]
  def on_timer(_name, _data, _ctx), do: :ok

  defp lay(spot, i), do: {:spawn, @egg, spot, %{tag: {:egg, i}}}

  defp dist({ax, ay, az}, {bx, by, bz}),
    do: :math.sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by) + (az - bz) * (az - bz))
end
