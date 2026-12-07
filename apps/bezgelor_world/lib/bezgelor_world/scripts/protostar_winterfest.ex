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
