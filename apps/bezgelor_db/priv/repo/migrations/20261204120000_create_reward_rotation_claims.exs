defmodule BezgelorDb.Repo.Migrations.CreateRewardRotationClaims do
  use Ecto.Migration

  # The group finder's reward rotation bonuses a character has received
  # (BezgelorWorld.Rewards.Rotations): one row per character, content and rotation, so a
  # restart does not pay a bonus twice.
  def change do
    create table(:reward_rotation_claims) do
      add(:character_id, references(:characters, on_delete: :delete_all), null: false)
      add(:content_id, :integer, null: false)
      add(:ends_at, :utc_datetime, null: false)
      add(:rewards, {:array, :map}, null: false, default: [])
      timestamps(type: :utc_datetime, updated_at: false)
    end

    create(unique_index(:reward_rotation_claims, [:character_id, :content_id, :ends_at]))
  end
end
