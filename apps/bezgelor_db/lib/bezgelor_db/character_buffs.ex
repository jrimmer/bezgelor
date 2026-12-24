defmodule BezgelorDb.CharacterBuffs do
  @moduledoc """
  The persistent buffs of a character, for the next login. Which buffs these are, when they are written and how they go
  on again is `BezgelorWorld.Spell.CarriedBuffs`'s. The rows stay while the character is in the game, so that a server
  that crashes loses little; each write takes the place of the one before.
  """

  import Ecto.Query

  alias BezgelorDb.{Repo, WriteBehind}
  alias BezgelorDb.Schema.{Character, CharacterBuff}

  @typedoc "A buff: the milliseconds each of its rows (Spell4Effects id) has left, nil when it lasts until removed."
  @type buff :: %{
          spell4_id: pos_integer(),
          stacks: pos_integer(),
          rows: %{pos_integer() => integer() | nil}
        }

  @doc "Keep `buffs`, in their order, in place of all kept before. Queued (`WriteBehind`), the newest write only."
  @spec put(integer(), [buff()]) :: :ok
  def put(character_id, buffs) do
    at = DateTime.utc_now()

    rows =
      for buff <- buffs do
        left = Map.new(buff.rows, fn {row, ms} -> {Integer.to_string(row), ms} end)

        %{
          character_id: character_id,
          spell4_id: buff.spell4_id,
          stacks: buff.stacks,
          rows: left,
          kept_at: at
        }
      end

    write = fn ->
      Repo.transaction(fn ->
        Repo.delete_all(of(character_id))
        # (A character deleted meanwhile has none.)
        if rows != [] and Repo.exists?(where(Character, id: ^character_id)),
          do: Repo.insert_all(CharacterBuff, rows)
      end)
    end

    WriteBehind.enqueue(character_id, :character, write, key: :buffs, what: "persistent buffs")
  end

  @doc "The buffs kept for the character, in their order, each with the time since they were written (`away_ms`)."
  @spec get(integer()) :: [map()]
  def get(character_id) do
    # A logout a moment ago may still be writing them.
    _ = WriteBehind.flush(character_id, [:character])

    for buff <- character_id |> of() |> order_by(:id) |> Repo.all() do
      left = Map.new(buff.rows, fn {row, ms} -> {String.to_integer(row), ms} end)
      away = max(DateTime.diff(DateTime.utc_now(), buff.kept_at, :millisecond), 0)
      %{spell4_id: buff.spell4_id, stacks: buff.stacks, rows: left, away_ms: away}
    end
  end

  defp of(character_id), do: where(CharacterBuff, [b], b.character_id == ^character_id)
end
