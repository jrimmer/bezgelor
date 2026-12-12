defmodule BezgelorWorld.Housing.Community do
  @moduledoc """
  Community housing: a community (guild type 7) has a residence on the
  community map (world 3174, HousingMapInfo 8), on its public property 105,
  created the first time it is needed. Its members place their own residence
  on one of the map's five private properties (100-104, property index 0-4):
  the residence moves there (its `community_id` is the community's residence)
  and is shown, with its plots and decor, to everyone on the community's map.

  Requests (all from the player's connection):

    * the placed residences list and the random list of public communities;
    * placing the player's residence on a property, and taking it back home;
    * the community's privacy and name (its leader);
    * donating decor from the player's residence to the community's crate.

  A community's identity on the wire is its residence id with bit 40 set, so a
  visit by identity (ClientHousingVisit) tells it from a character's.
  """

  import Bitwise

  alias BezgelorData.Housing, as: Data
  alias BezgelorDb.Housing, as: Db
  alias BezgelorProtocol.Packets.World.Housing, as: P
  alias BezgelorWorld.Guild.{Manager, Types}
  alias BezgelorWorld.Housing
  alias BezgelorWorld.Housing.{Names, Rules}

  require Logger

  @world 3174
  @public_property 105
  @first_private_property 100
  @private_properties 5
  @identity_tag 1 <<< 40
  # ResidencePrivacyLevel: 0 public, 3 private.
  @public 0
  @private 3

  @doc "The community map (World 3174, Map/CommunityHousing)."
  def world_id, do: @world

  @doc "The wire identity of a community's residence."
  def identity(residence_id), do: residence_id ||| @identity_tag

  @doc "The community residence id an identity names, or nil."
  def from_identity(id) when is_integer(id) and (id &&& @identity_tag) != 0, do: id &&& @identity_tag - 1
  def from_identity(_), do: nil

  @doc "The community (mirror view) a character belongs to, or nil."
  def guild_of(character_id), do: Manager.guild_of_type(character_id, Types.community())

  @doc "The residence of community `guild` (`%{id, name}`), created when it has none."
  def ensure(%{id: gid, name: name}) do
    case Db.community_of(gid) do
      nil ->
        attrs = Map.merge(Rules.default_remodel(), %{property_info_id: @public_property, name: name, privacy_level: @public})
        r = Db.create_community(gid, attrs, Rules.default_plots(@public_property))
        Logger.info("[Housing] created community residence #{r && r.id} for #{name} (#{gid})")
        r

      r ->
        r
    end
  end

  @doc "ClientHousingRequestRandomCommunityList: up to 50 public communities."
  def random_list do
    rows = Db.random_communities(50)

    [
      %P.ServerHousingRandomCommunityList{
        communities: for(r <- rows, do: %{id: identity(r.id), name: r.name, owner_name: leader_name(r.guild_id)})
      }
    ]
  end

  @doc "ClientHousingRequestCommunityPlacedResidencesList: the residences placed in the player's community."
  def placed_list(session) do
    with %{} = guild <- guild_of(session[:character_id]),
         %{id: cid} <- ensure(guild) do
      [placed_packet(cid)]
    else
      _ -> [%P.ServerHousingPlacedResidencesList{residences: []}]
    end
  end

  defp placed_packet(community_id) do
    %P.ServerHousingPlacedResidencesList{
      residences:
        for r <- Db.placed(community_id) do
          %{id: r.id, owner_name: (r.owner && r.owner.name) || "", index: r.property_info_id - @first_private_property}
        end
    }
  end

  @doc """
  ClientHousingRequestCommunityPlacement: the player's residence moves to the
  community's private property `index` (0-4), if it is free.
  """
  def place(session, index) do
    character = session[:character]

    with true <- index in 0..(@private_properties - 1) || {:error, :invalid_index},
         %{} = guild <- guild_of(character.id) || {:error, :not_in_community},
         %{id: cid} <- ensure(guild) || {:error, :no_community},
         {:ok, own} <- Housing.ensure_residence(character),
         property = @first_private_property + index,
         true <- not Enum.any?(Db.placed(cid), &(&1.property_info_id == property and &1.id != own.id)) || {:error, :taken},
         {:ok, _} <- Db.update(own.id, %{community_id: cid, property_info_id: property}) do
      Logger.info("[Housing] #{character.name} placed residence #{own.id} in community #{cid} at #{index}")
      [placed_packet(cid)]
    else
      {:error, reason} ->
        Logger.warning("[Housing] #{character.name} community placement #{index} refused: #{inspect(reason)}")
        []
    end
  end

  @doc "ClientHousingCommunityRemoval: the player's residence goes back to its own plot."
  def remove(session) do
    character = session[:character]

    case Housing.residence_of(character.id) do
      %{id: rid, community_id: cid} when is_integer(cid) ->
        Db.update(rid, %{community_id: nil, property_info_id: Data.residence_property()})
        Logger.info("[Housing] #{character.name} took residence #{rid} out of community #{cid}")
        [placed_packet(cid)]

      _ ->
        []
    end
  end

  @doc "ClientHousingCommunityPrivacyLevel: public or private (the community's leader)."
  def set_privacy(session, private?) do
    with {:ok, r} <- led_community(session) do
      Db.update(r.id, %{privacy_level: if(private?, do: @private, else: @public)})
      [%P.ServerHousingBasics{residence_id: r.id, privacy_flags: Rules.privacy_flags(if(private?, do: @private, else: @public))}]
    else
      _ -> []
    end
  end

  @doc "ClientHousingCommunityRename: the community's residence name (its leader). Answers ServerHousingCommunityRename."
  def rename(session, name) do
    case led_community(session) do
      {:ok, r} ->
        case Names.validate(name) do
          {:ok, name} ->
            Db.update(r.id, %{name: name})
            [%P.ServerHousingCommunityRename{community: identity(r.id), result: 0}]

          {:error, code} ->
            [%P.ServerHousingCommunityRename{community: identity(r.id), result: code}]
        end

      _ ->
        []
    end
  end

  @doc "ClientHousingCommunityDonate: decor of the player's residence goes into the community's crate."
  def donate(session, decor) do
    character = session[:character]

    with %{} = guild <- guild_of(character.id),
         %{id: cid} <- ensure(guild),
         %{id: own} <- Housing.residence_of(character.id) do
      n = Db.move_decor(own, cid, Enum.map(decor, & &1.decor_id))
      Logger.info("[Housing] #{character.name} donated #{n} decor to community #{cid}")
    end

    []
  end

  defp led_community(session) do
    cid = session[:character_id]

    with %{leader_id: ^cid} = guild <- guild_of(cid),
         %{} = r <- ensure(guild),
         do: {:ok, r}
  end

  defp leader_name(gid) do
    with %{leader_id: lid} when is_integer(lid) <- Manager.guild(gid),
         %{name: name} <- BezgelorDb.Characters.get_character(lid) do
      name
    else
      _ -> ""
    end
  end
end
