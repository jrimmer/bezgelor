defmodule BezgelorDb.Repo.Migrations.AddStuckReadyAt do
  use Ecto.Migration

  # The Stuck window's free death (Spell4 52577, BezgelorWorld.Recall): when its 20 minute
  # cooldown ends, so that logging out or changing zone does not reset it. Null means ready.
  def change do
    alter table(:characters) do
      add(:stuck_ready_at, :utc_datetime)
    end
  end
end
