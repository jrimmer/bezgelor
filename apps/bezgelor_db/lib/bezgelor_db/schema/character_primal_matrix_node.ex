defmodule BezgelorDb.Schema.CharacterPrimalMatrixNode do
  @moduledoc "The allocations a character has in one PrimalMatrixNode."
  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  schema "character_primal_matrix_nodes" do
    belongs_to :character, BezgelorDb.Schema.Character
    field :node_id, :integer
    field :allocations, :integer, default: 0

    timestamps(type: :utc_datetime)
  end

  def changeset(node, attrs) do
    node
    |> cast(attrs, [:character_id, :node_id, :allocations])
    |> validate_required([:character_id, :node_id, :allocations])
    |> validate_number(:allocations, greater_than_or_equal_to: 0, less_than: 256)
    |> unique_constraint([:character_id, :node_id])
    |> foreign_key_constraint(:character_id)
  end
end
