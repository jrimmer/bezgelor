defmodule BezgelorCore.Zone do
  @moduledoc """
  Starting locations and spawn points.

  ## Factions

  - 166: Dominion
  - 167: Exile

  ## CharacterCreationStart (CharacterCreation.tbl `characterCreationStartEnum`)

  The final client's CharacterCreation table enables Novice (4), Veteran (3)
  and Level 50 (5) rows for every race and class, a few Demo01/Demo02 (1/2)
  rows, and has every Arkship (0) row disabled (docs/research/2026-10-11-npe.md):

  - 4 Novice: the faction's arkship, level 1: Exile, the Gambler's Ruin
    (world 1537); Dominion, the Destiny (world 1634).
  - 3 Veteran: the faction starting zone of the race on Nexus, level 3 (its
    rows carry 1710 xp): Exile Human/Granok Northern Wilds, Aurin/Mordesh
    Everstar Grove; Dominion Cassian/Mechari Levian Bay, Draken/Chua Crimson
    Isle (NexusForever `character_create`, by race).
  - 5 Level 50: the faction capital (Thayd / Illium), level 50, one Character
    Boost Token.
  - 1, 2 Demo: their xp's level, on Nexus like Veteran (design: no demo world).
  - 0 Arkship: disabled in the client; a request starts the Novice tutorial.

  Existing characters spawn at their last saved position.
  """

  @type spawn_location :: %{
          world_id: non_neg_integer(),
          zone_id: non_neg_integer(),
          position: {float(), float(), float()},
          rotation: {float(), float(), float()}
        }

  @creation_start_arkship 0
  @creation_start_demo01 1
  @creation_start_demo02 2
  @creation_start_nexus 3
  @creation_start_pretutorial 4
  @creation_start_level50 5

  # Novice: the New Player Experience, world 3460, WorldLocation2 51596
  # (NexusForever character_create, every race).
  @novice_start %{
    world_id: 3460,
    zone_id: 6009,
    position: {29.1286, -853.8716, -560.188},
    rotation: {-2.751458, 0.0, 0.0}
  }

  # Novice: the faction's arkship, at the Cryo Awakening Protocol start. Exile,
  # the Gambler's Ruin (world 1537, WorldLocation2 50230); Dominion, the Destiny
  # (world 1634, WorldLocation2 50231).
  @exile_arkship_start %{world_id: 1537, zone_id: 4813, position: {4605.65, -7.57, 495.0}, rotation: {0.0, 0.0, 0.0}}
  @dominion_arkship_start %{world_id: 1634, zone_id: 4844, position: {4088.16, -7.54, -3.65}, rotation: {0.0, 0.0, 0.0}}

  # Veteran starts (NexusForever character_create, creationStart 3), each beside
  # the receiver of the New Player Experience's Bon Voyage in that zone. Zone
  # ids are the WorldZones there: Landing Site, Greenleaf Glade, Stormcaller
  # Landing, Mondo's Beachhead; the capitals' Champion's Corner and
  # Conqueror's Square.
  @northern_wilds %{world_id: 426, zone_id: 648, position: {4110.71, -658.6249, -5145.48}, rotation: {0.317613, 0.0, 0.0}}
  @everstar_grove %{world_id: 990, zone_id: 1417, position: {-771.823, -904.2852, -2269.56}, rotation: {-1.1214035, 0.0, 0.0}}
  @levian_bay %{world_id: 1387, zone_id: 1411, position: {-3835.341, -980.2174, -6050.524}, rotation: {-0.45682, 0.0, 0.0}}
  @crimson_isle %{world_id: 870, zone_id: 1236, position: {-8261.398, -995.471, -242.3648}, rotation: {-2.215535, 0.0, 0.0}}

  # Level 50 starts: the capitals (NexusForever character_create, creationStart 5).
  @exile_level50_start %{world_id: 51, zone_id: 4959, position: {4074.34, -797.8368, -2399.37}, rotation: {0.0, 0.0, 0.0}}
  @dominion_level50_start %{world_id: 22, zone_id: 4957, position: {-3343.58, -887.4646, -536.03}, rotation: {-0.7632219, 0.0, 0.0}}

  # Faction2 and Race ids (NexusForever Faction / Race)
  @faction_dominion 166
  @faction_exile 167
  @race_aurin 4
  @race_mordesh 16
  @race_draken 5
  @race_chua 13

  @doc """
  The starting location of a new character from its CharacterCreationStart,
  Faction2 and race (the Veteran start depends on the race).

  ## Examples

      iex> Zone.starting_location(4, 167, 1).world_id
      1537

      iex> Zone.starting_location(4, 166, 1).world_id
      1634

      iex> Zone.starting_location(3, 167, 4).world_id
      990

      iex> Zone.starting_location(3, 166, 13).world_id
      870

      iex> Zone.starting_location(5, 166, 1).world_id
      22
  """
  @spec starting_location(non_neg_integer(), non_neg_integer(), non_neg_integer() | nil) :: spawn_location()
  def starting_location(creation_start, faction_id, race \\ nil)

  def starting_location(start, @faction_exile, _race) when start in [@creation_start_pretutorial, @creation_start_arkship],
    do: @exile_arkship_start

  def starting_location(start, _faction, _race) when start in [@creation_start_pretutorial, @creation_start_arkship],
    do: @dominion_arkship_start

  def starting_location(start, faction, race)
      when start in [@creation_start_nexus, @creation_start_demo01, @creation_start_demo02],
      do: veteran_start(faction, race)

  def starting_location(@creation_start_level50, @faction_dominion, _race), do: @dominion_level50_start
  def starting_location(@creation_start_level50, _faction, _race), do: @exile_level50_start
  def starting_location(_start, _faction, _race), do: @novice_start

  @doc "The Veteran start on Nexus of a faction and race."
  @spec veteran_start(non_neg_integer(), non_neg_integer() | nil) :: spawn_location()
  def veteran_start(@faction_dominion, race) when race in [@race_draken, @race_chua], do: @crimson_isle
  def veteran_start(@faction_dominion, _race), do: @levian_bay
  def veteran_start(_exile, race) when race in [@race_aurin, @race_mordesh], do: @everstar_grove
  def veteran_start(_exile, _race), do: @northern_wilds

  @doc """
  Every start location of the game (the Veteran starts on Nexus, the capitals, the New Player
  Experience): the places a new character appears, and so the "entry" of the world they lie in.
  """
  @spec starts() :: [spawn_location()]
  def starts do
    [@northern_wilds, @everstar_grove, @levian_bay, @crimson_isle, @exile_level50_start, @dominion_level50_start, @novice_start, @exile_arkship_start, @dominion_arkship_start]
  end

  @doc "The New Player Experience start (Novice)."
  @spec novice_start() :: spawn_location()
  def novice_start, do: @novice_start

  @doc """
  The default spawn of a faction (a character without a saved position): its
  Human / Cassian Veteran start.

  ## Examples

      iex> Zone.default_spawn(166).world_id
      1387

      iex> Zone.default_spawn(167).world_id
      426
  """
  @spec default_spawn(non_neg_integer()) :: spawn_location()
  def default_spawn(@faction_dominion), do: @levian_bay
  def default_spawn(_), do: @northern_wilds

  @doc """
  Get spawn location for a character.

  Returns the character's saved position if valid, otherwise
  returns the default spawn for their faction.

  ## Examples

      iex> character = %{world_id: 100, world_zone_id: 5, location_x: 1.0, location_y: 2.0, location_z: 3.0, rotation_x: 0.0, rotation_y: 0.0, rotation_z: 0.0, faction_id: 167}
      iex> Zone.spawn_location(character)
      %{world_id: 100, zone_id: 5, position: {1.0, 2.0, 3.0}, rotation: {0.0, 0.0, 0.0}}
  """
  @spec spawn_location(map()) :: spawn_location()
  def spawn_location(character) do
    if valid_position?(character) do
      %{
        world_id: character.world_id,
        zone_id: character.world_zone_id,
        position: {
          character.location_x || 0.0,
          character.location_y || 0.0,
          character.location_z || 0.0
        },
        rotation: {
          character.rotation_x || 0.0,
          character.rotation_y || 0.0,
          character.rotation_z || 0.0
        }
      }
    else
      default_spawn(character.faction_id)
    end
  end

  @doc """
  Check if a character has a valid saved position.
  """
  @spec valid_position?(map()) :: boolean()
  def valid_position?(character) do
    character.world_id != nil and character.world_id > 0
  end

  @doc """
  Get the Exile faction ID.
  """
  @spec exile_faction_id() :: non_neg_integer()
  def exile_faction_id, do: @faction_exile

  @doc """
  Get the Dominion faction ID.
  """
  @spec dominion_faction_id() :: non_neg_integer()
  def dominion_faction_id, do: @faction_dominion
end
