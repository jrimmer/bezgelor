defmodule BezgelorDb.Repo.Migrations.AddEssencesToCharacterCurrencies do
  use Ecto.Migration

  # The Primal Matrix essences, CurrencyType 11-14 (Crimson, Cobalt, Viridian, Violet): a character's
  # own, spent on its matrix nodes.
  def change do
    alter table(:character_currencies) do
      add :crimson_essence, :bigint, default: 0, null: false
      add :cobalt_essence, :bigint, default: 0, null: false
      add :viridian_essence, :bigint, default: 0, null: false
      add :violet_essence, :bigint, default: 0, null: false
    end
  end
end
