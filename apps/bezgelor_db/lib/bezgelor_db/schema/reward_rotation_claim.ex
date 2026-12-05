defmodule BezgelorDb.Schema.RewardRotationClaim do
  @moduledoc """
  A reward rotation bonus a character has received, until that rotation ends (`ends_at`).
  `rewards` are the locked entries the group finder shows as done.
  """
  use Ecto.Schema

  @type t :: %__MODULE__{}

  schema "reward_rotation_claims" do
    field :character_id, :integer
    field :content_id, :integer
    field :ends_at, :utc_datetime
    field :rewards, {:array, :map}, default: []

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
