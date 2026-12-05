defmodule BezgelorData.UnitFlags do
  @moduledoc """
  The unit flags a creature is shown with right after it is created (ServerUnitFlags).

  `priv/data/creature_unit_flags.json` holds, per Creature2 id, only the bits the server adds to
  or takes from the client's own columns: `[flags_added, flags_removed, ui_added, ui_removed]`.
  The columns themselves (`Creature2.flags`, `uiFlags`) come from the extracted table and are
  not in the repository. A creature without an entry, or without a table row, has none. Read once.
  """

  import Bitwise

  alias BezgelorData.Store

  @file_name "creature_unit_flags.json"

  @doc "`{flags, ui_flags}` for a Creature2 id, or nil."
  @spec get(non_neg_integer() | nil) :: {non_neg_integer(), non_neg_integer()} | nil
  def get(creature_id) when is_integer(creature_id) do
    with [add, remove, ui_add, ui_remove] <- Map.get(all(), creature_id),
         {:ok, row} <- Store.get_creature_full(creature_id) do
      {combine(Map.get(row, :flags), add, remove), combine(Map.get(row, :uiFlags), ui_add, ui_remove)}
    else
      _ -> nil
    end
  end

  def get(_creature_id), do: nil

  defp combine(column, add, remove), do: ((column || 0) ||| add) &&& bnot(remove) &&& 0xFFFFFFFF

  @doc "Every entry: `%{creature_id => [add, remove, ui_add, ui_remove]}`."
  @spec all() :: %{non_neg_integer() => [non_neg_integer()]}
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
         {:ok, %{"creature_unit_flag_bits" => rows}} <- Jason.decode(body) do
      for {id, bits} <- rows, {creature, ""} <- [Integer.parse(id)], into: %{}, do: {creature, bits}
    else
      _ -> %{}
    end
  end
end
