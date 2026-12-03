defmodule BezgelorDb.Repo.Migrations.AddRentalMountToCharacters do
  use Ecto.Migration

  # A Provisionary mount licence's buff (Spell4Group 576, BezgelorWorld.Zone.RentalMountHooks):
  # which licence spell gave it and when it ends, so that logging out or changing world
  # does not take it away (the rental mount's summon spell needs it, Prerequisite 36100).
  # Null means no licence buff. Two nullable columns with no default: adding them does
  # not rewrite the table, and rolling back drops them.
  def change do
    alter table(:characters) do
      add :rental_mount_spell, :integer
      add :rental_mount_until, :utc_datetime
    end
  end
end
