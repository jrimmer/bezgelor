defmodule BezgelorDb.CharacterBuffsTest do
  @moduledoc "The persistent buffs of a character between a logout and the next login (migration 20261224080000)."
  use BezgelorDb.DataCase

  alias BezgelorDb.{CharacterBuffs, Repo, WriteBehind}
  alias BezgelorDb.Schema.CharacterBuff

  @moduletag no_client_data: :database

  @flask %{spell4_id: 52_848, stacks: 1, rows: %{125_147 => 14_000_000}}
  @toy %{spell4_id: 88_394, stacks: 2, rows: %{231_572 => nil}}

  test "kept in their order until the next write" do
    {_account, character} = account_with_character()
    assert CharacterBuffs.get(character.id) == []
    assert :ok = CharacterBuffs.put(character.id, [@toy, @flask])
    assert [%{away_ms: away}, _] = kept = CharacterBuffs.get(character.id)
    assert away in 0..5_000
    assert Enum.map(kept, &Map.delete(&1, :away_ms)) == [@toy, @flask]
    # They stay for a server that crashes, until the next write.
    assert [_, _] = CharacterBuffs.get(character.id)
    CharacterBuffs.put(character.id, [])
    assert CharacterBuffs.get(character.id) == []
  end

  test "a later write's take the place of the earlier ones; another character's stay" do
    {_account, character} = account_with_character()
    {_account, other} = account_with_character()
    CharacterBuffs.put(other.id, [@toy])
    CharacterBuffs.put(character.id, [@toy, @flask])
    WriteBehind.flush(character.id)
    CharacterBuffs.put(character.id, [@flask])
    assert [%{spell4_id: 52_848}] = CharacterBuffs.get(character.id)
    assert [%{spell4_id: 88_394}] = CharacterBuffs.get(other.id)
  end

  test "a mount licence with time left is taken over from its two columns, one that ran out is not" do
    # (loaded already when this run has just migrated the database)
    migration = Module.concat(BezgelorDb.Repo.Migrations, "MoveRentalMountsToCharacterBuffs")

    [file] =
      Path.wildcard(
        Application.app_dir(:bezgelor_db, "priv/repo/migrations/20261224081000_*.exs")
      )

    Code.ensure_loaded?(migration) || Code.require_file(file)
    {_account, rider} = account_with_character()
    {_account, late} = account_with_character()

    for {character, seconds} <- [{rider, 3_600}, {late, -5}] do
      Repo.query!(
        "UPDATE characters SET rental_mount_spell = 77503, rental_mount_until = timezone('utc', now()) + $2 * interval '1 second' WHERE id = $1",
        [character.id, seconds]
      )
    end

    Repo.query!(migration.take_over())

    assert [%{spell4_id: 77_503, stacks: 1, rows: %{202_577 => left}, away_ms: away}] =
             CharacterBuffs.get(rider.id)

    assert_in_delta left, 3_600_000, 2_000
    assert away < 5_000
    assert CharacterBuffs.get(late.id) == []
  end

  test "they go with the character" do
    {_account, character} = account_with_character()
    CharacterBuffs.put(character.id, [@flask])
    WriteBehind.flush(character.id)
    Repo.delete!(character)
    assert Repo.all(CharacterBuff) == []
    # A write that comes after does no harm.
    assert :ok = CharacterBuffs.put(character.id, [@flask])
    assert CharacterBuffs.get(character.id) == []
  end
end
