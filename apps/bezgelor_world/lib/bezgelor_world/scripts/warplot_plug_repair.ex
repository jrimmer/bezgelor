defmodule BezgelorWorld.Scripts.WarplotPlugRepair do
  @moduledoc """
  "Warplot Plug Repair - 1 Resource Per 20 Structure Points" (Spell4 43715, on the Warplot ability bar): cast on
  one of the team's plug structure units in a match, it restores structure for Nano-Paks, one per 20 points. The
  match's map script does it (`BezgelorWorld.Scripts.WarplotMatch`, signal `:plug_repair`).
  """
  use BezgelorWorld.Script, spell: 43_715

  @impl true
  def on_cast(player, _spell4_id, [unit | _], _ctx) when is_integer(unit),
    do: [{:signal, :map, :plug_repair, %{player: player, unit: unit}}]

  def on_cast(_player, _spell4_id, _targets, _ctx), do: :ok
end
