defmodule BezgelorDb.PrimalMatrix do
  @moduledoc """
  A character's Primal Matrix allocations (`BezgelorDb.Schema.CharacterPrimalMatrixNode`), and taking
  new ones: the essences (account currencies) are taken and the allocations recorded in one
  transaction, so a repeated request never charges or grants twice.
  """

  import Ecto.Query

  alias BezgelorDb.{AccountCurrencies, Repo}
  alias BezgelorDb.Schema.CharacterPrimalMatrixNode, as: Node

  @doc "A character's allocations: `%{node_id => allocations}`."
  @spec nodes(integer()) :: %{non_neg_integer() => non_neg_integer()}
  def nodes(character_id) do
    from(n in Node, where: n.character_id == ^character_id and n.allocations > 0, select: {n.node_id, n.allocations})
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  Add `adds` (`%{node_id => allocations}`) to a character, paying `costs` (`%{currency_id => amount}`)
  from its account. Returns the character's allocations after it, or `{:error, :insufficient_funds}`
  with nothing changed.
  """
  @spec allocate(integer(), integer(), map(), map()) :: {:ok, map()} | {:error, term()}
  def allocate(character_id, account_id, adds, costs) do
    Repo.transaction(fn ->
      for {currency, amount} <- costs, amount > 0 do
        case AccountCurrencies.subtract(account_id, currency, amount, "primal_matrix") do
          {:ok, _} -> :ok
          {:error, reason} -> Repo.rollback(reason)
        end
      end

      for {node_id, added} <- adds, added > 0 do
        %Node{}
        |> Node.changeset(%{character_id: character_id, node_id: node_id, allocations: added})
        |> Repo.insert!(
          on_conflict: [inc: [allocations: added], set: [updated_at: DateTime.utc_now(:second)]],
          conflict_target: [:character_id, :node_id]
        )
      end

      nodes(character_id)
    end)
  end
end
