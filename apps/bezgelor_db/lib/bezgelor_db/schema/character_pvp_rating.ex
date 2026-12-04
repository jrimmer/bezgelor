defmodule BezgelorDb.Schema.CharacterPvpRating do
  @moduledoc """
  A character's personal PvP rating for one season and rating type (0 2v2, 1 3v3, 2 5v5,
  3 battleground, 4 warplot), with its wins, losses and draws.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "character_pvp_ratings" do
    belongs_to :character, BezgelorDb.Schema.Character
    field :season, :integer
    field :rating_type, :integer
    field :rating, :integer, default: 0
    field :wins, :integer, default: 0
    field :losses, :integer, default: 0
    field :draws, :integer, default: 0

    timestamps(type: :utc_datetime)
  end

  @fields [:character_id, :season, :rating_type, :rating, :wins, :losses, :draws]

  def changeset(rating, attrs) do
    rating
    |> cast(attrs, @fields)
    |> validate_required([:character_id, :season, :rating_type])
    |> validate_inclusion(:rating_type, 0..4)
    |> validate_number(:season, greater_than_or_equal_to: 0, less_than: 256)
    |> unique_constraint([:character_id, :season, :rating_type])
    |> foreign_key_constraint(:character_id)
  end
end
