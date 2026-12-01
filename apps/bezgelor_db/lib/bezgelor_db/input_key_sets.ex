defmodule BezgelorDb.InputKeySets do
  @moduledoc """
  Stored keybindings (bez-wk8o): the account's key set and each character's
  (`BezgelorDb.Schema.InputKeySet`), as NexusForever's AccountKeybindingManager and
  CharacterKeybindingManager keep them.

  A save replaces the whole set: the client sends every binding of the set (BiInputKeySet), and a
  binding it leaves out is deleted (NexusForever KeybindingSet.Update). An owner with no row has
  no saved bindings, and the client then uses its defaults.

  A binding is a map with the 13 fields of the client's Binding, atom keys in and out:
  `input_action_id` (14 bits), then `device_enum_00..02`, `code_00..02`, `meta_keys_00..02` and
  `event_type_00..02` (uint32 each).
  """

  import Ecto.Query

  alias BezgelorDb.Repo
  alias BezgelorDb.Schema.InputKeySet

  @fields ~w(input_action_id device_enum_00 device_enum_01 device_enum_02 code_00 code_01 code_02
             meta_keys_00 meta_keys_01 meta_keys_02 event_type_00 event_type_01 event_type_02)a

  @type owner :: {:account, integer()} | {:character, integer()}

  @doc "The 13 binding fields, in wire order."
  def fields, do: @fields

  @doc "The stored bindings of `owner` (`[]` when none), ordered by input action."
  @spec get(owner()) :: [map()]
  def get(owner) do
    case Repo.one(owner_query(owner)) do
      nil -> []
      %InputKeySet{bindings: bindings} -> Enum.map(bindings, &from_row/1)
    end
  end

  @doc """
  Replace `owner`'s set with `bindings` (one per input action; a later binding of the same action
  wins). Saving nothing over nothing stores nothing.
  """
  @spec put(owner(), [map()]) :: :ok | {:error, term()}
  def put(owner, bindings) when is_list(bindings) do
    rows =
      bindings
      |> Enum.reverse()
      |> Enum.uniq_by(& &1.input_action_id)
      |> Enum.sort_by(& &1.input_action_id)
      |> Enum.map(&to_row/1)

    if rows == [] and Repo.one(owner_query(owner)) == nil do
      :ok
    else
      upsert(owner, rows)
    end
  end

  defp upsert(owner, rows) do
    {column, id} = column(owner)

    %InputKeySet{}
    |> InputKeySet.changeset(%{column => id, bindings: rows})
    |> Repo.insert(
      on_conflict: {:replace, [:bindings, :updated_at]},
      conflict_target: {:unsafe_fragment, "(#{column}) WHERE #{column} IS NOT NULL"}
    )
    |> case do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp owner_query(owner) do
    case column(owner) do
      {:account_id, id} -> from(s in InputKeySet, where: s.account_id == ^id)
      {:character_id, id} -> from(s in InputKeySet, where: s.character_id == ^id)
    end
  end

  defp column({:account, id}) when is_integer(id), do: {:account_id, id}
  defp column({:character, id}) when is_integer(id), do: {:character_id, id}

  defp to_row(binding), do: Map.new(@fields, &{Atom.to_string(&1), Map.fetch!(binding, &1)})

  defp from_row(row), do: Map.new(@fields, &{&1, Map.get(row, Atom.to_string(&1), 0)})
end
