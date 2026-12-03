defmodule BezgelorData.CreatureAbilities do
  @moduledoc """
  The combat abilities of a Creature2 beyond its auto-attack: the Spell4 ids an
  unscripted creature casts in a fight (`BezgelorWorld.Zone.CreatureCombat`).

  The client tables do not say which spells a creature casts (Creature2Action has
  no cast action, and NexusForever has none either; docs/research/2026-10-10-spell-effects.md),
  so the lists come from two files, read once and cached:

    * **reference**: the ability lists of the archived Jabbithole creature pages
      (`ground_truth/jabbithole_creatures.json`, built by `tools/ground_truth/build_facts.py`;
      each creature's `abilities` fact lists `spell4_id`s). The public repository does not
      ship this file. It is read from the extracted data directory when it is there
      (`BezgelorData.DataDir.resolve/1`), else from `priv/data`.
    * **designed**: `creature_abilities.json` in `priv/data` (or the extracted data
      directory), `{"creatures": {"<creature2 id>": {"abilities": [spell4 ids],
      "provenance", "basis"}}}`. An entry replaces the reference list for that creature;
      `"abilities": []` turns abilities off for it.

  A creature with neither keeps its auto-attack only. Which of the listed spells it
  actually casts (auto-attacks and passives are left out) is decided by the world
  (`CreatureCombat`), which can see the Spell4 rows.
  """

  alias BezgelorData.DataDir

  require Logger

  @designed "creature_abilities.json"
  @reference "ground_truth/jabbithole_creatures.json"
  @key {__MODULE__, :index}

  @type source :: :designed | :reference

  @doc "The ability Spell4 ids listed for a Creature2 id ([] when none are known)."
  @spec spell_ids(term()) :: [pos_integer()]
  def spell_ids(creature_id) when is_integer(creature_id) do
    case Map.get(index(), creature_id) do
      {_source, ids} -> ids
      nil -> []
    end
  end

  def spell_ids(_creature_id), do: []

  @doc "Where a creature's list came from: `:designed`, `:reference` or nil."
  @spec source(term()) :: source() | nil
  def source(creature_id) do
    case Map.get(index(), creature_id) do
      {source, _ids} -> source
      nil -> nil
    end
  end

  @doc "How many creatures have a list, by source."
  @spec counts() :: %{source() => non_neg_integer()}
  def counts do
    index()
    |> Map.values()
    |> Enum.frequencies_by(fn {source, _ids} -> source end)
  end

  @doc "The cached index `%{creature_id => {source, [spell4_id]}}`, built on first use."
  @spec index() :: %{non_neg_integer() => {source(), [pos_integer()]}}
  def index do
    case :persistent_term.get(@key, nil) do
      nil ->
        reference_path = DataDir.resolve(@reference)
        index = build(DataDir.resolve(@designed), reference_path)
        :persistent_term.put(@key, index)
        counts = counts()

        Logger.info(
          "[CreatureAbilities] ability lists for #{map_size(index)} creatures " <>
            "(#{Map.get(counts, :reference, 0)} archived, #{Map.get(counts, :designed, 0)} designed)" <>
            if(File.exists?(reference_path),
              do: "",
              else:
                "; no #{@reference}: unscripted creatures without a designed list only auto-attack"
            )
        )

        index

      index ->
        index
    end
  end

  @doc "Drops the cache (the files are read again on next use)."
  @spec reload() :: :ok
  def reload do
    :persistent_term.erase(@key)
    :ok
  end

  @doc "Replaces the cached index (tests); `reload/0` goes back to the files."
  @spec put_index(%{non_neg_integer() => {source(), [pos_integer()]}}) :: :ok
  def put_index(index) when is_map(index), do: :persistent_term.put(@key, index)

  @doc """
  Builds the index from a designed file and a reference file (either may be missing):
  the designed entries replace the reference ones.
  """
  @spec build(String.t(), String.t()) :: %{non_neg_integer() => {source(), [pos_integer()]}}
  def build(designed_path, reference_path) do
    reference =
      for {id, ids} <- read_reference(reference_path), into: %{}, do: {id, {:reference, ids}}

    designed =
      for {id, ids} <- read_designed(designed_path), into: %{}, do: {id, {:designed, ids}}

    Map.merge(reference, designed)
  end

  # Jabbithole: {"creatures": {"<id>": {"abilities": {"value": [{"spell4_id", "name"}], ...}}}}
  defp read_reference(path) do
    with {:ok, %{"creatures" => creatures}} when is_map(creatures) <- read_json(path) do
      for {id, rec} <- creatures,
          creature_id = to_id(id),
          creature_id != nil,
          ids = rec |> get_in(["abilities", "value"]) |> spell4_ids(),
          ids != [],
          do: {creature_id, ids}
    else
      _ -> []
    end
  end

  # Designed: {"creatures": {"<id>": {"abilities": [ids]}}}; an empty list is kept (it disables).
  defp read_designed(path) do
    with {:ok, %{"creatures" => creatures}} when is_map(creatures) <- read_json(path) do
      for {id, %{"abilities" => abilities}} when is_list(abilities) <- creatures,
          creature_id = to_id(id),
          creature_id != nil,
          do: {creature_id, spell4_ids(abilities)}
    else
      _ -> []
    end
  end

  defp read_json(path) do
    with true <- File.exists?(path),
         {:ok, body} <- File.read(path),
         {:ok, doc} <- Jason.decode(body) do
      {:ok, doc}
    else
      false ->
        :missing

      error ->
        Logger.warning("[CreatureAbilities] could not read #{path}: #{inspect(error)}")
        :error
    end
  end

  defp spell4_ids(list) when is_list(list) do
    list
    |> Enum.map(fn
      %{"spell4_id" => id} -> id
      id -> id
    end)
    |> Enum.filter(&(is_integer(&1) and &1 > 0))
    |> Enum.uniq()
  end

  defp spell4_ids(_), do: []

  defp to_id(id) when is_integer(id) and id > 0, do: id

  defp to_id(id) when is_binary(id) do
    case Integer.parse(id) do
      {n, ""} when n > 0 -> n
      _ -> nil
    end
  end

  defp to_id(_), do: nil
end
