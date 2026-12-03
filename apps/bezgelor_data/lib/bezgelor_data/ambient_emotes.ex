defmodule BezgelorData.AmbientEmotes do
  @moduledoc """
  The emotes a creature plays on its own while it is not fighting (a guard's
  salute, a vendor's wave), per Creature2 id, from
  `priv/data/creature_ambient_emotes.json`: `gap_ms`, the usual time between
  two of them, and `emotes`, `[emote_id, weight]` pairs (Emotes). A creature
  without an entry plays none. Read once.
  """

  @file_name "creature_ambient_emotes.json"

  @doc "`%{gap_ms: ms, emotes: [{emote_id, weight}]}` for a Creature2 id, or nil."
  @spec get(non_neg_integer() | nil) :: %{gap_ms: pos_integer(), emotes: [{pos_integer(), pos_integer()}]} | nil
  def get(creature_id) when is_integer(creature_id), do: Map.get(all(), creature_id)
  def get(_creature_id), do: nil

  @doc "An emote of `entry`, picked by weight; `rand` returns a float in [0, 1)."
  @spec pick(map(), (-> float())) :: pos_integer()
  def pick(%{emotes: [{first, _} | _] = emotes}, rand \\ &:rand.uniform/0) do
    roll = rand.() * (emotes |> Enum.map(&elem(&1, 1)) |> Enum.sum())

    Enum.reduce_while(emotes, roll, fn {emote, weight}, left ->
      if left < weight, do: {:halt, {:picked, emote}}, else: {:cont, left - weight}
    end)
    |> case do
      {:picked, emote} -> emote
      _rounding -> first
    end
  end

  @doc "Every entry, by Creature2 id."
  @spec all() :: %{non_neg_integer() => map()}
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
         {:ok, %{"creature_ambient_emotes" => rows}} <- Jason.decode(body) do
      for {id, %{"gap_ms" => gap, "emotes" => emotes}} <- rows,
          {creature, ""} <- [Integer.parse(id)],
          is_integer(gap) and gap > 0,
          pairs = for([e, w] <- emotes, is_integer(e) and is_integer(w) and w > 0, do: {e, w}),
          pairs != [],
          into: %{},
          do: {creature, %{gap_ms: gap, emotes: pairs}}
    else
      _ -> %{}
    end
  end
end
