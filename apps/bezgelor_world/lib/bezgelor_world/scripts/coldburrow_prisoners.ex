defmodule BezgelorWorld.Scripts.ColdburrowPrisoners do
  @moduledoc """
  The Exile prisoners of Coldburrow Cavern (Northern Wilds, world 426) for "Indigenous Intelligence"
  (quest 3668), objective 4745 "Rescue Exile Prisoners inside Coldburrow Cavern" (count 5).

  A prisoner is two units at one spot: the Skeech cocoon, Imprisoned Survivor 14124 (display
  PRP_GoodieBag_Skeetch_YellowGreen_000, TargetGroup 7261, the objective's own target), and the
  Exile held in it, Captured Exile Survivor 12487 (male) or 12488 (female) (TargetGroup 1112). Both
  have an activate spell, "Freeing Prisoner" (46773, 48903).

  The NexusForever capture has two cocoons (spawns 491 and 492) and no Exile. The Jabbithole archive
  (retail sightings, Jabbithole creatures 841 and 27694 "Captured Exile Survivor", 27689 "Imprisoned
  Survivor", Coldburrow Cavern) saw prisoners at the eighteen spots of `spots/0`, both units at the same
  metre where both were seen; the two captured cocoons stand on two of them. Sebastian, 2026-12-11:
  these are the prisoners that are missing.

  At load the script puts an Exile at every spot (male and female in turn) and a cocoon at every spot
  the capture has none (`cocoon_spots/0`). Spot heights: the archive's whole metres to the metre's
  middle (x + 0.5, y - 0.5, z - 0.5), as the Whitevale/Ellevar calibration of the Farside spawns
  found. Freeing an Exile counts for 4745 as freeing a cocoon does
  (`ObjectiveRules` `@designed_credit_units`). Designed (docs/design/designed-values.md,
  "Coldburrow Cavern prisoners"): the units the script spawns and the Exiles' credit. Logs nothing.
  """
  use BezgelorWorld.Script, map: [426]

  @cocoon 14_124
  @male 12_487
  @female 12_488

  # Jabbithole coordinates (whole metres, as stored) of the prisoners.
  @raw [
    {4911, -709, -5673},
    {4948, -708, -5677},
    {4965, -705, -5666},
    {4971, -706, -5739},
    {4989, -709, -5759},
    {4991, -707, -5690},
    {4995, -709, -5763},
    {4995, -720, -5722},
    {5002, -720, -5717},
    {5011, -710, -5776},
    {5016, -708, -5702},
    {5034, -711, -5676},
    {5041, -717, -5707},
    {5044, -715, -5756},
    {5056, -710, -5796},
    {5060, -710, -5794},
    {5062, -711, -5791},
    {5076, -712, -5749}
  ]

  # The capture's two cocoons (spawns 491, 492).
  @captured [{4965.535, -705.1281, -5666.395}, {4971.736, -706.2438, -5739.497}]
  @same_spot 2.0

  @doc "The eighteen prisoner spots (Jabbithole whole metres to the metre's middle)."
  def spots, do: for({x, y, z} <- @raw, do: {x + 0.5, y - 0.5, z - 0.5})

  @doc "The spots that get a cocoon: those with no captured cocoon within 2 m."
  def cocoon_spots,
    do: Enum.reject(spots(), fn s -> Enum.any?(@captured, &(dist(&1, s) <= @same_spot)) end)

  @doc "The Exile held at spot `i` (0-based): male and female in turn."
  def exile(i), do: if(rem(i, 2) == 0, do: @male, else: @female)

  @impl true
  def on_load(_ctx) do
    exiles =
      for {spot, i} <- Enum.with_index(spots()),
          do: {:spawn, exile(i), spot, %{tag: {:exile, i}}}

    cocoons =
      for {spot, i} <- Enum.with_index(cocoon_spots()),
          do: {:spawn, @cocoon, spot, %{tag: {:cocoon, i}}}

    passive =
      for {_, _, _, %{tag: tag}} <- exiles ++ cocoons,
          do: {:set_flags, {:spawned, tag}, %{passive: true, stationary: true}}

    {exiles ++ cocoons ++ passive, %{}}
  end

  defp dist({ax, ay, az}, {bx, by, bz}),
    do: :math.sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by) + (az - bz) * (az - bz))
end
