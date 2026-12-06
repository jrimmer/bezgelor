defmodule BezgelorWorld.Scripts.ShadesEveMapScript do
  @moduledoc """
  The Shade's Eve instance (world 3044, ShadesEveInstance): every arrival plays GC122, the Shade's Eve intro
  (`BezgelorWorld.Cinematic.ShadesEveIntro`), at the start of the Stygian Thicket.
  """
  use BezgelorWorld.Script, map: 3044

  @impl true
  def on_add_to_map(%{type: :player, guid: guid}, _ctx),
    do: [{:cinematic, guid, BezgelorWorld.Cinematic.ShadesEveIntro}]

  def on_add_to_map(_entity, _ctx), do: :ok
end
