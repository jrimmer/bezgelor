defmodule BezgelorWorld.Warplots.Layout do
  @moduledoc """
  Where a war party's plugs stand in a Warplot match: its Warplot's plots (the residence on the sky map,
  `BezgelorWorld.Housing.Warplot`) moved to its side's property in the arena (HousingPropertyInfo 97 Red,
  98 Blue: the same nine plots), each plug as its structure unit (`BezgelorData.Housing.warplot_structure/1`)
  at the centre of the plot's WorldSocket.

  Plot 0 (the Main Foundation) has no structure unit: it is the Warplot itself, not a target.
  """

  alias BezgelorData.Housing, as: Data
  alias BezgelorDb.Housing, as: Db

  @properties %{0 => 97, 1 => 98}

  @doc "The arena property of a team (Red 0: 97, Blue 1: 98)."
  def property(team), do: Map.fetch!(@properties, team)

  @doc """
  The structures of war party `gid` for `team`: `[%{index, plug_item_id, creature_id, tiers, position}]`.
  Empty when the war party has no Warplot yet.
  """
  @spec structures(integer() | nil, 0 | 1) :: [map()]
  def structures(nil, _team), do: []

  def structures(gid, team) do
    with %{id: rid} <- Db.community_of(gid),
         %{plots: plots} <- Db.load(rid) do
      sockets = Map.new(Data.plots_for_property(property(team)), &{&1.housingPropertyPlotIndex, &1.worldSocketId})
      for plot <- plots, plot.index > 0, plug = plot.plug_item_id, plug > 0, entry = place(plot.index, plug, sockets), entry != nil, do: entry
    else
      _ -> []
    end
  end

  defp place(index, plug, sockets) do
    with [base | _] = tiers <- Data.warplot_structure(plug),
         socket_id when is_integer(socket_id) <- sockets[index],
         %{} = s <- Data.plot_socket(socket_id) do
      %{
        index: index,
        plug_item_id: plug,
        creature_id: base,
        tiers: tiers,
        position: {(s.x_min + s.x_max) / 2, s.y, (s.z_min + s.z_max) / 2}
      }
    else
      _ -> nil
    end
  end
end
