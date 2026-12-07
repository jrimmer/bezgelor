defmodule BezgelorWorld.Scripts.ProtostarWinterfestMapScript do
  @moduledoc """
  The Protostar Winterfest SuperMall (world 3094): every arrival plays
  Phineas Rotostar's welcome (`BezgelorWorld.Cinematic.ProtostarHolidayIntro`).
  """
  use BezgelorWorld.Script, map: 3094

  @impl true
  def on_add_to_map(%{type: :player, guid: guid}, _ctx),
    do: [{:cinematic, guid, BezgelorWorld.Cinematic.ProtostarHolidayIntro}]

  def on_add_to_map(_entity, _ctx), do: :ok
end

defmodule BezgelorWorld.Scripts.ProtostarWinterfest.Event do
  @moduledoc """
  The SuperMall's public event 679: each station's units arrive when its step
  begins (the instance spawns of the step's phase: the Deals, each store's
  Doorbuster presents, the corrupted bots and clerks of Slashing Prices, the
  Fire Sale's merchandise and snow piles, the Toybots and mines of Batteries
  Not Included, the main event's barriers and turrets).
  """
  use BezgelorWorld.Script, public_event: 679

  alias BezgelorWorld.Scripts.Expedition

  @impl true
  def on_public_event_phase(phase, _ctx), do: Expedition.phase_actions(3094, phase)
end
