defmodule BezgelorDb.Repo.Migrations.CreateCharacterPvpRatings do
  use Ecto.Migration

  # A character's personal PvP ratings, one row per season and rating type (0 2v2, 1 3v3, 2 5v5,
  # 3 battleground, 4 warplot): the rating and the wins, losses and draws.
  def change do
    create table(:character_pvp_ratings) do
      add :character_id, references(:characters, on_delete: :delete_all), null: false
      add :season, :integer, null: false
      add :rating_type, :integer, null: false
      add :rating, :integer, null: false, default: 0
      add :wins, :integer, null: false, default: 0
      add :losses, :integer, null: false, default: 0
      add :draws, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:character_pvp_ratings, [:character_id, :season, :rating_type])
  end
end
