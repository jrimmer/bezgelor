defmodule BezgelorDb.Repo.Migrations.AddElderPoints do
  use Ecto.Migration

  # Elder Points, earned instead of experience at level 50: the gauge toward the next Elder Gem (75 000 points a
  # gem) and the points earned in all, the two values ServerElderPoints (0x01A4) and ServerPlayerCreate carry.
  def change do
    alter table(:characters) do
      add(:elder_points, :integer, default: 0, null: false)
      add(:elder_points_total, :integer, default: 0, null: false)
    end
  end
end
