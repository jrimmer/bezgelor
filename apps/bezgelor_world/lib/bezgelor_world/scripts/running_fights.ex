defmodule BezgelorWorld.Scripts.RunningFights do
  @moduledoc """
  Starts the running fights of `designed_running_fights.json` in their zones
  (`BezgelorWorld.Script.RunningFight`): Whitevale's Gas 'n' Guzzle. A fight in another world needs
  that world's id here.
  """
  use BezgelorWorld.Script, map: [51]

  alias BezgelorWorld.Script.{Context, RunningFight}

  @impl true
  def on_load(ctx),
    do: ctx |> Context.zone() |> elem(0) |> RunningFight.fights() |> RunningFight.on_load(ctx)

  @impl true
  def on_timer(name, data, ctx), do: RunningFight.on_timer(name, data, ctx)
end
