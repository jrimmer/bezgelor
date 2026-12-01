defmodule BezgelorDb.Repo.Migrations.CreateInputKeySets do
  @moduledoc """
  Keybindings (bez-wk8o, production report 30: keybindings were never saved).

  The client keeps two editable key sets, the account's and each character's (NexusForever
  AccountKeybinding / CharacterKeybinding). It saves one by sending BiInputKeySet (0x056F) with
  the whole set, which replaces what is stored, and asks for one with ClientRequestInputKeySet
  (0x0570). Which set a character uses is ClientSetInputKeySet (0x0571, the InputSets enum:
  3 account, 4 character), sent back in ServerPlayerCreate's `InputKeySet`.

  `input_key_sets` holds one row per set: exactly one of `account_id` and `character_id`, and the
  bindings as a list of maps (one per input action, the 13 fields of the client's Binding).
  `characters.input_key_set` holds the chosen set; 0 (Default1, the client's defaults) for every
  existing character, which is what the server has always sent.

  Reversible: down drops the table and the column. No existing data is changed; every existing
  character keeps 0.
  """
  use Ecto.Migration

  def change do
    create table(:input_key_sets) do
      add :account_id, references(:accounts, on_delete: :delete_all)
      add :character_id, references(:characters, on_delete: :delete_all)
      add :bindings, {:array, :map}, null: false, default: []

      timestamps(type: :utc_datetime)
    end

    create constraint(:input_key_sets, :input_key_sets_one_owner,
             check: "num_nonnulls(account_id, character_id) = 1"
           )

    create unique_index(:input_key_sets, [:account_id], where: "account_id IS NOT NULL")
    create unique_index(:input_key_sets, [:character_id], where: "character_id IS NOT NULL")

    alter table(:characters) do
      add :input_key_set, :smallint, null: false, default: 0
    end
  end
end
