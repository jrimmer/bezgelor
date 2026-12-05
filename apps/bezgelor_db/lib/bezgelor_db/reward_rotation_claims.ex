defmodule BezgelorDb.RewardRotationClaims do
  @moduledoc """
  The reward rotation bonuses each character has received. A bonus is taken with one insert
  (`take/4`), so it cannot be paid twice, also across a restart. Ended rows are removed
  when the character takes another.
  """

  import Ecto.Query

  alias BezgelorDb.Repo
  alias BezgelorDb.Schema.RewardRotationClaim

  @doc "Take content `content_id`'s bonus of the rotation ending at `ends_at`: `:ok`, or `:taken`."
  @spec take(integer(), integer(), DateTime.t(), DateTime.t()) :: :ok | :taken
  def take(character_id, content_id, %DateTime{} = ends_at, %DateTime{} = now) do
    RewardRotationClaim
    |> where([c], c.character_id == ^character_id and c.ends_at <= ^now)
    |> Repo.delete_all()

    row = %{
      character_id: character_id,
      content_id: content_id,
      ends_at: DateTime.truncate(ends_at, :second),
      rewards: [],
      inserted_at: DateTime.truncate(now, :second)
    }

    case Repo.insert_all(RewardRotationClaim, [row], on_conflict: :nothing) do
      {1, _} -> :ok
      {0, _} -> :taken
    end
  end

  @doc "Record what a taken bonus locked."
  @spec record(integer(), integer(), DateTime.t(), [map()]) :: :ok
  def record(character_id, content_id, %DateTime{} = ends_at, rewards) do
    ends_at = DateTime.truncate(ends_at, :second)

    RewardRotationClaim
    |> where([c], c.character_id == ^character_id and c.content_id == ^content_id and c.ends_at == ^ends_at)
    |> Repo.update_all(set: [rewards: rewards])

    :ok
  end

  @doc "The rows of `character_id` whose rotation is still under way at `now`."
  @spec current(integer(), DateTime.t()) :: [RewardRotationClaim.t()]
  def current(character_id, %DateTime{} = now) do
    RewardRotationClaim
    |> where([c], c.character_id == ^character_id and c.ends_at > ^now)
    |> order_by([c], c.content_id)
    |> Repo.all()
  end
end
