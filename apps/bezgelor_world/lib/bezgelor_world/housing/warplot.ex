defmodule BezgelorWorld.Housing.Warplot do
  @moduledoc """
  A war party's Warplot: the residence its members build on the Warplot sky map (World 1940, HousingMapInfo 6),
  on property 96. It is a residence owned by the war party (`guild_owner_id`, as a community's), created the
  first time it is needed, with the property's nine plots: plot 0 (plot type 52) holds the Warplot Main
  Foundation (HousingPlugItem 343), plots 1-8 the plugs the members place (travel, vehicle, large, small, super
  weapon and raid plots, plot types 47-53). Its instance is keyed by the residence, so every member joins it.

  Getting there: the recall menu's Warplot command (GameFormula 838: Spell4 42408 "Teleport to Warplot") casts
  a spell whose WarplotTeleport effect (type 48, no data) the server resolves to this entrance
  (`destination/1`, the property's WorldLocation2 33015).

  In a match (World 1610) the two war parties' Warplots stand on properties 97 and 98 (HousingMapInfo 4), with
  the same plot layout (`BezgelorWorld.Warplots.Match`).
  """

  alias BezgelorDb.Housing, as: Db
  alias BezgelorWorld.Guild.{Manager, Types}
  alias BezgelorWorld.Housing
  alias BezgelorWorld.Housing.Rules

  require Logger

  @world 1940
  @property 96
  @foundation 343

  @doc "The Warplot sky map."
  def world_id, do: @world

  @doc "The war party (mirror view) a character belongs to, or nil."
  def war_party_of(character_id), do: Manager.guild_of_type(character_id, Types.war_party())

  @doc "The plots of a new Warplot on `property` (96 at home, 97 / 98 in a match): the foundation on plot 0."
  def plots(property \\ @property) do
    for plot <- Rules.default_plots(property),
        do: if(plot.index == 0, do: %{plot | plug_item_id: @foundation, build_state: plot.build_state}, else: plot)
  end

  @doc "The Warplot residence of war party `guild` (`%{id, name}`), created when it has none."
  def ensure(%{id: gid, name: name}) do
    case Db.community_of(gid) do
      nil ->
        attrs = Map.merge(Rules.default_remodel(), %{property_info_id: @property, name: name, privacy_level: 3})
        r = Db.create_community(gid, attrs, plots())
        Logger.info("[Warplot] created the Warplot #{r && r.id} of #{name} (#{gid})")
        r

      r ->
        r
    end
  end

  @doc "Where the Warplot teleport takes a character: its war party's Warplot entrance, or `{:error, reason}`."
  @spec destination(integer() | nil) :: {:ok, map()} | {:error, atom()}
  def destination(character_id) when is_integer(character_id) do
    case war_party_of(character_id) do
      nil ->
        {:error, :not_in_war_party}

      guild ->
        case ensure(guild) do
          %{} = residence -> {:ok, Housing.entrance(residence)}
          _ -> {:error, :no_warplot}
        end
    end
  end

  def destination(_), do: {:error, :not_in_war_party}
end
