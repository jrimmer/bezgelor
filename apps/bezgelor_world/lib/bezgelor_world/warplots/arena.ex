defmodule BezgelorWorld.Warplots.Arena do
  @moduledoc """
  The housing view of a Warplot match (world 1610, HousingMapInfo 4): the two sides' Warplots as residences on
  the arena's properties (97 Red, 98 Blue), sent with the map entry.

  The client holds the loading screen of a housing world (World.type 2, 5, 7 or 8: the arena is 8) until it has a
  residence whose plots are all built, plot 0 included (0x1403e8000, 0x1405b19b0): without them it never sends
  ClientEnteredWorld. Each side's Warplot is its war party's (`BezgelorWorld.Housing.Warplot`) moved to the
  side's property; a side without a war party gets the bare Warplot (the Main Foundation alone).
  """

  alias BezgelorDb.Housing, as: Db
  alias BezgelorProtocol.Packets.World.Housing, as: P
  alias BezgelorWorld.Housing.{Residence, Rules, Warplot}
  alias BezgelorWorld.Warplots.Layout

  @world 1610
  # Residence ids for a side without a war party: never a database id.
  @bare_id %{0 => 0x7FFF_FF00, 1 => 0x7FFF_FF01}

  @doc "The arena world."
  def world_id, do: @world

  @doc "The housing packets of the arena for a zone whose match teams are `teams` (`%{character_id => team}`)."
  @spec snapshot(map()) :: [struct()]
  def snapshot(teams) do
    now = DateTime.utc_now()
    residences = for team <- [0, 1], do: residence(team, war_party(teams, team))

    [%P.ServerHousingResidences{residences: Enum.map(residences, &Residence.packet_residence/1)}] ++
      for(r <- residences, do: %P.ServerHousingPlots{residence_id: r.id, plots: Residence.packet_plots(r, now, settled: true)}) ++
      P.decor_messages([])
  end

  # The war party most of a side's players belong to.
  defp war_party(teams, team) do
    teams
    |> Enum.filter(fn {_cid, t} -> t == team end)
    |> Enum.map(fn {cid, _} -> Warplot.war_party_of(cid) end)
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies_by(& &1.id)
    |> Enum.max_by(fn {_gid, n} -> n end, fn -> nil end)
    |> case do
      {gid, _} -> Enum.find_value(teams, fn {cid, _} -> (g = Warplot.war_party_of(cid)) && g.id == gid && g end)
      nil -> nil
    end
  end

  # A side's Warplot on its arena property: the war party's residence with its plots moved there.
  defp residence(team, nil), do: bare(team)

  defp residence(team, guild) do
    with %{id: rid} <- Warplot.ensure(guild),
         %{} = row <- Db.load(rid) do
      property = Layout.property(team)
      r = Residence.from_db(row)
      infos = Map.new(BezgelorData.Housing.plots_for_property(property), &{&1.housingPropertyPlotIndex, &1.id})
      plots = Map.new(r.plots, fn {i, p} -> {i, %{p | plot_info_id: Map.get(infos, i, p.plot_info_id)}} end)
      %{r | property_info_id: property, plots: plots}
    else
      _ -> bare(team)
    end
  end

  defp bare(team) do
    property = Layout.property(team)

    Rules.default_remodel()
    |> Map.merge(%{
      id: @bare_id[team],
      owner_id: nil,
      guild_owner_id: nil,
      community_id: nil,
      name: "",
      property_info_id: property,
      privacy_level: 3,
      sky_wallpaper_id: 0,
      music_id: 0,
      ground_wallpaper_id: 0,
      flags: 0,
      resource_sharing: 0,
      garden_sharing: 0,
      owner_name: nil,
      decor: %{},
      neighbours: %{},
      plots: Map.new(Warplot.plots(property), &{&1.index, Map.put(&1, :upkeep_expires_at, nil)})
    })
  end
end
