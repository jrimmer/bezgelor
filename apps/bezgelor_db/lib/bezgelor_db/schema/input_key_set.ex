defmodule BezgelorDb.Schema.InputKeySet do
  @moduledoc """
  One editable key set: the account's (`account_id`) or a character's (`character_id`), never
  both. `bindings` is the whole set the client last saved, one map per input action with the 13
  fields of the client's Binding (`"input_action_id"`, `"device_enum_00"` ...). See
  `BezgelorDb.InputKeySets`.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "input_key_sets" do
    belongs_to :account, BezgelorDb.Schema.Account
    belongs_to :character, BezgelorDb.Schema.Character
    field :bindings, {:array, :map}, default: []

    timestamps(type: :utc_datetime)
  end

  def changeset(set, attrs) do
    set
    |> cast(attrs, [:account_id, :character_id, :bindings])
    |> check_constraint(:account_id, name: :input_key_sets_one_owner)
    |> unique_constraint(:account_id)
    |> unique_constraint(:character_id)
  end
end
