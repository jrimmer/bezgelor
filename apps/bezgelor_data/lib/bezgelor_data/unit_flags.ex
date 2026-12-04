defmodule BezgelorData.UnitFlags do
  @moduledoc """
  The unit flags a creature is shown with right after it is created
  (ServerUnitFlags): its Creature2 flags with the bits the server adds, and its
  UI flags, per Creature2 id, from `priv/data/creature_unit_flags.json`. A
  creature without an entry sends none. Read once.
  """

  @file_name "creature_unit_flags.json"

  @doc "`{flags, ui_flags}` for a Creature2 id, or nil."
  @spec get(non_neg_integer() | nil) :: {non_neg_integer(), non_neg_integer()} | nil
  def get(creature_id) when is_integer(creature_id), do: Map.get(all(), creature_id)
  def get(_creature_id), do: nil

  @doc "Every entry: `%{creature_id => {flags, ui_flags}}`."
  @spec all() :: %{non_neg_integer() => {non_neg_integer(), non_neg_integer()}}
  def all do
    case :persistent_term.get({__MODULE__, :all}, nil) do
      nil ->
        all = load()
        :persistent_term.put({__MODULE__, :all}, all)
        all

      all ->
        all
    end
  end

  defp load do
    path = Path.join(:code.priv_dir(:bezgelor_data), "data/" <> @file_name)

    with {:ok, body} <- File.read(path),
         {:ok, %{"creature_unit_flags" => rows}} <- Jason.decode(body) do
      for {id, [flags, ui_flags]} <- rows, {creature, ""} <- [Integer.parse(id)], into: %{}, do: {creature, {flags, ui_flags}}
    else
      _ -> %{}
    end
  end
end
