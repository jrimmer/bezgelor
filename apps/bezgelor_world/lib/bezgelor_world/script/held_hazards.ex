defmodule BezgelorWorld.Script.HeldHazards do
  @moduledoc """
  The hazards that keep the level their instance document names, whatever the level of the boss that throws them.

  A hazard is never of a lower level than its boss (`level/3`): a veteran expedition's boss is level 50, and its
  document names the normal run's level alone. The spells listed here are held back from that rule, so on veteran they
  hit for what the document's level gives them. A spell is held when a player cannot answer it (designed):

    * the time from its telegraph to its first hit, less 0.2 s of reaction, is under 1 s;
    * or it is shorter than the way out of the telegraph (its radius and half a metre, at 7 m/s);
    * or the first hit lands before anything is drawn.

  The times and shapes are the client's (Spell4, SpellPhase, TelegraphDamage: derived). An entry goes when its spell gets
  a warning that passes. The list and the yardstick are in docs/design/designed-values.md ("A veteran expedition's
  creatures are all of its veteran level").
  """

  @held %{
    38_625 => "Missile Swarm: hits as soon as it is cast, 4 m, no warning",
    38_727 => "Exterminate: the first of ten hits at 1.47 s, its circle drawn from 1.5 s",
    41_827 => "Skuttling Barrage: hits as soon as it is cast, 4 m, no warning",
    42_560 => "Caustic Leap: the ring of its second hit shows 1.1 s before it",
    50_007 => "Tempest Strike: each of its nine circles shows 1.0 s before it hits",
    51_329 =>
      "Storm of Vengeance: 20 m round the player, the first hit at 1.75 s, 2.9 s to run out of it",
    54_827 => "Wild Barrage: the first hit at 0.53 s",
    55_848 => "Firestorm: the first hit at 0.6 s",
    57_129 => "Splattering Slime: burns from the moment it lands, 8 m, no warning of its own"
  }

  @doc "The held spells: `%{Spell4 id => reason}`."
  @spec all() :: %{pos_integer() => String.t()}
  def all, do: @held

  @doc "Is this hazard spell held at its document's level?"
  @spec held?(term()) :: boolean()
  def held?(spell4_id), do: is_map_key(@held, spell4_id)

  @doc "The level a hazard spell is cast at: its document's if it is held, else no lower than the boss's (nil: unknown)."
  @spec level(term(), pos_integer(), pos_integer() | nil) :: pos_integer()
  def level(spell4_id, document, boss) do
    if boss == nil or held?(spell4_id), do: document, else: max(document, boss)
  end
end
