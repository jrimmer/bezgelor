defmodule BezgelorDb.PvpRatings do
  @moduledoc "Personal PvP ratings (`BezgelorDb.Schema.CharacterPvpRating`)."

  import Ecto.Query

  alias BezgelorDb.Repo
  alias BezgelorDb.Schema.CharacterPvpRating

  @doc "A character's ratings, every season and type."
  @spec list(integer()) :: [CharacterPvpRating.t()]
  def list(character_id),
    do: Repo.all(from(r in CharacterPvpRating, where: r.character_id == ^character_id, order_by: [:season, :rating_type]))

  @doc "Set one season and type's rating, wins, losses and draws (insert or update)."
  @spec put(map()) :: {:ok, CharacterPvpRating.t()} | {:error, Ecto.Changeset.t()}
  def put(attrs) do
    %CharacterPvpRating{}
    |> CharacterPvpRating.changeset(attrs)
    |> Repo.insert(
      on_conflict: {:replace, [:rating, :wins, :losses, :draws, :updated_at]},
      conflict_target: [:character_id, :season, :rating_type]
    )
  end
end
