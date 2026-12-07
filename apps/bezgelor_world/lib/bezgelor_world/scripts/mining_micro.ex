defmodule BezgelorWorld.Scripts.MiningMicro do
  @moduledoc """
  The Spelunker countdown in the Whitevale, Celestion and Galeras mines.
  Hazard 103 counts down from its maximum in the client tables. At zero,
  the player casts its expiry spell and returns through the instance exit.
  """
  use BezgelorWorld.Script, map: [3159, 3162, 3164]

  alias BezgelorProtocol.Packets.World.{ServerHazardAction, ServerHazardList}
  alias BezgelorWorld.Hazard
  alias BezgelorWorld.Script.Context

  @hazard 103
  @second_ms 1_000

  @impl true
  def on_add_to_map(%{type: :player, guid: guid}, ctx) do
    case Hazard.entry(@hazard) do
      %{meterMaxValue: seconds} = hazard when seconds > 0 ->
        expires_at = ctx.now + seconds * @second_ms

        meter_packets(guid, hazard, seconds) ++
          [{:timer, {:spelunker, guid}, @second_ms, {expires_at, hazard}}]

      _ ->
        :ok
    end
  end

  def on_add_to_map(_entity, _ctx), do: :ok

  @impl true
  def on_remove_from_map(%{type: :player, guid: guid}, _ctx),
    do: [{:cancel_timer, {:spelunker, guid}}]

  def on_remove_from_map(_entity, _ctx), do: :ok

  @impl true
  def on_timer({:spelunker, guid} = timer, {expires_at, hazard} = data, ctx) do
    if Context.player(ctx, guid) do
      remaining = max(expires_at - ctx.now, 0)
      seconds = div(remaining + @second_ms - 1, @second_ms)

      actions =
        if remaining == 0 do
          [{:apply_aura, guid, hazard.spell4IdDamage}, {:leave_instance, guid}]
        else
          [{:timer, timer, min(remaining, @second_ms), data}]
        end

      meter_packets(guid, hazard, seconds) ++ actions
    else
      :ok
    end
  end

  def on_timer(_name, _data, _ctx), do: :ok

  defp meter_packets(guid, hazard, seconds) do
    meter = %{
      id: @hazard,
      type: hazard.hazardTypeEnum,
      meter: seconds,
      max: hazard.meterMaxValue,
      flags: [0, 1, 1, 0, 1]
    }

    [
      {:packet, guid, %ServerHazardList{hazards: [meter]}},
      {:packet, guid, %ServerHazardAction{id: @hazard, action: :updated}}
    ]
  end
end
