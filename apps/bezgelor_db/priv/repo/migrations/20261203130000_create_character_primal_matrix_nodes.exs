defmodule BezgelorDb.Repo.Migrations.CreateCharacterPrimalMatrixNodes do
  use Ecto.Migration

  # A character's Primal Matrix: the allocations of each PrimalMatrixNode it has taken.
  def change do
    create table(:character_primal_matrix_nodes) do
      add :character_id, references(:characters, on_delete: :delete_all), null: false
      add :node_id, :integer, null: false
      add :allocations, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end

    create unique_index(:character_primal_matrix_nodes, [:character_id, :node_id])
  end
end
