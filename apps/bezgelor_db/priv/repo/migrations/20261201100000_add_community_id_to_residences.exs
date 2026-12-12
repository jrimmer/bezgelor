defmodule BezgelorDb.Repo.Migrations.AddCommunityIdToResidences do
  use Ecto.Migration

  # A residence placed in a community: the community's residence (its property
  # is then one of the community map's private properties, 100-104).
  def change do
    alter table(:residences) do
      add :community_id, references(:residences, on_delete: :nilify_all)
    end

    create index(:residences, [:community_id])
    create index(:residences, [:guild_owner_id])
  end
end
