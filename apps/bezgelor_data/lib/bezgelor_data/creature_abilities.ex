defmodule BezgelorData.CreatureAbilities do
  @moduledoc """
  The abilities a creature uses in combat besides its auto-attack, per
  Creature2 id, from `priv/data/creature_combat_abilities.json`: each is
  `{spell4_id, gap_ms, self?}`, the Spell4 it casts, the usual time between two
  casts of it, and whether it is cast on the creature itself (an area around
  it, a buff) rather than on its target. A creature without an entry uses its
  auto-attack only. Read once.
  """

  @file_name "creature_combat_abilities.json"

  @type ability :: {pos_integer(), pos_integer(), boolean()}

  @doc "The abilities of a Creature2 id (`[]` when it has none)."
  @spec get(non_neg_integer() | nil) :: [ability()]
  def get(creature_id) when is_integer(creature_id), do: Map.get(all(), creature_id, [])
  def get(_creature_id), do: []

  @doc "Every entry, by Creature2 id."
  @spec all() :: %{non_neg_integer() => [ability()]}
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
         {:ok, %{"creature_combat_abilities" => rows}} <- Jason.decode(body) do
      for {id, abilities} <- rows,
          {creature, ""} <- [Integer.parse(id)],
          list = for([spell, gap, self?] <- abilities, is_integer(spell) and is_integer(gap) and gap > 0, do: {spell, gap, self? == true}),
          list != [],
          into: %{},
          do: {creature, list}
    else
      _ -> %{}
    end
  end
end
