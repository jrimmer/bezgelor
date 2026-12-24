defmodule BezgelorDb.Repo.Migrations.MoveRentalMountsToCharacterBuffs do
  use Ecto.Migration

  # A Provisionary mount licence's buff is kept like any persistent buff now (BezgelorDb.CharacterBuffs). A licence with
  # time left goes along. The two columns it had on `characters` stay, so that an older release can still run.
  def up, do: execute(take_over())
  def down, do: :ok

  @doc "The licences with time left, as `character_buffs`: the spell's lasting row (Spell4Effects id) and its milliseconds."
  def take_over do
    """
    INSERT INTO character_buffs (character_id, spell4_id, stacks, rows, kept_at)
    SELECT c.id, l.spell, 1,
           jsonb_build_object(l.row, floor(extract(epoch FROM c.rental_mount_until - timezone('utc', now())) * 1000)::bigint),
           timezone('utc', now())
    FROM characters c
    JOIN (VALUES (77357, '202173'), (77501, '202557'), (77503, '202577'), (77505, '202579'), (80223, '212115'))
      AS l (spell, row) ON l.spell = c.rental_mount_spell
    WHERE c.rental_mount_until > timezone('utc', now())
    """
  end
end
