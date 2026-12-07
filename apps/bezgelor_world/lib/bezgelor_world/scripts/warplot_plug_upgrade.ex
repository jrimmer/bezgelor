defmodule BezgelorWorld.Scripts.WarplotPlugUpgrade do
  @moduledoc """
  "PvP - Spell - Warplot Plug Upgrade" (Spell4 43718, effect WarplotPlugUpgrade 124, on the Warplot ability bar):
  cast on one of the team's plug structure units in a match, it upgrades the plug one tier for Nano-Paks. The
  match's map script does it (`BezgelorWorld.Scripts.WarplotMatch`, signal `:plug_upgrade`).
  """
  use BezgelorWorld.Script, spell: 43_718

  @impl true
  def on_cast(player, _spell4_id, [unit | _], _ctx) when is_integer(unit),
    do: [{:signal, :map, :plug_upgrade, %{player: player, unit: unit}}]

  def on_cast(_player, _spell4_id, _targets, _ctx), do: :ok
end
