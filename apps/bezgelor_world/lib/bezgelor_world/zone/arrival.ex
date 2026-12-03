defmodule BezgelorWorld.Zone.Arrival do
  @moduledoc """
  The first moments of a player's arrival: after a world entry or an in-world teleport the
  client can still be showing its loading screen. For `grace_ms/0` a player who is arriving
  starts no proximity or zone public event and no creature picks it as a new foe
  (`CreatureCombat.aggro_target/3`, a scripted spawn's first target). It can still be hurt
  by what is already fighting, and attacking a creature starts the fight as always.

  A mitigation for a client crash seen once on arrival as a public event started and its
  creatures attacked (Megatech Station); the cause is not proven. The length is designed
  (docs/design/designed-values.md, "Arrival grace").
  """

  @doc "The grace in ms (`config :bezgelor_world, :arrival_grace_ms`; 0 turns it off)."
  @spec grace_ms() :: non_neg_integer()
  def grace_ms, do: Application.get_env(:bezgelor_world, :arrival_grace_ms, 5_000)

  @doc "The player of `info` (a zone's player_info entry) has just arrived."
  @spec arrived(map()) :: map()
  def arrived(info), do: Map.put(info, :arriving_until, System.monotonic_time(:millisecond) + grace_ms())

  @doc "Is the player of `info` still arriving?"
  @spec arriving?(map() | nil) :: boolean()
  def arriving?(%{arriving_until: until}), do: System.monotonic_time(:millisecond) < until
  def arriving?(_info), do: false
end
