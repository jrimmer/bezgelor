defmodule BezgelorWorld.Zone.Breath do
  @moduledoc """
  A player's breath under water, as the retail server kept it.

    * The breath is Stat 19 (ServerEntityStatUpdateFloat), 100 at most: the client's own breath bar takes 100 as
      full (`UI/Hazards/hazards.lua`, `nBreathMax = 100`; the bar goes away when the breath is back to 100).
    * Under water it falls by BreathDecay, UnitProperty2 125 (0.8, the client's table), once a second: the retail
      sessions show Stat 19 going 100, 99.2, 98.4 ... one second apart (1 399 of 1 727 steps at 1.0 s). Out of the
      water it comes back by 25 a second, the step those sessions show most.
    * At 0 the player drowns: the retail server set the health to 0 at once with ServerPlayerHealthUpdate reason
      0x200. In the live game, health went straight to 0.
    * A player is under water when the water surface (`BezgelorData.Water`) is more than its race's swimming depth
      (Race.swimWaterDepth, 1.0 or 1.5 m) plus a body height of 1 m above its feet: swimming at the surface keeps
      the head out. The 1 m is a designed value (no table gives where the head is).

  `tick/2` runs every second from the zone's activity tick; it returns the zone state and the players who drowned,
  whose death the zone runs.
  """

  require Logger

  alias BezgelorData.Water
  alias BezgelorProtocol.Packets.World.{ServerEntityStatUpdateFloat, ServerPlayerHealthUpdate}

  @stat_breath 19
  @max 100.0
  @decay 0.8
  @recover 25.0
  @drown_mask 0x200
  @head 1.0

  @doc "The player's full breath, sent when the unit enters the map or revives."
  def full_packet(guid), do: packet(guid, @max)

  @doc "Reset and send the player's breath after a resurrection."
  def reset(state, guid, send) do
    send.(state, guid, full_packet(guid))

    update_in(state.player_info[guid], fn info ->
      info |> Map.put(:breath, @max) |> Map.delete(:under_water)
    end)
  end

  @doc "One second of breath for every player of the zone: `{state, drowned guids}`."
  @spec tick(map(), (map(), non_neg_integer(), struct() -> any())) :: {map(), [non_neg_integer()]}
  def tick(state, send) do
    Enum.reduce(state.player_info, {state, []}, fn {guid, info}, {state, drowned} ->
      with %{position: {x, y, z}, health: health} when is_integer(health) and health > 0 <- state.entities[guid] do
        old = Map.get(info, :breath, @max)
        under = under_water?(state.zone_id, {x, y, z}, info)

        new =
          cond do
            under -> max(Float.round(old - @decay, 2), 0.0)
            old < @max -> min(old + @recover, @max)
            true -> old
          end

        was_under = Map.get(info, :under_water, false)

        if under != was_under,
          do: Logger.info("[Breath] player #{guid} world #{state.zone_id} #{if under, do: "under water", else: "out of the water"} at #{inspect({x, y, z})}, breath #{old}")

        state = put_in(state.player_info[guid][:under_water], under)
        state = if new != old, do: put_in(state.player_info[guid][:breath], new), else: state
        if new != old, do: send.(state, guid, packet(guid, new))

        if under and new == 0.0 do
          Logger.info("[Breath] player #{guid} world #{state.zone_id} drowned at #{inspect({x, y, z})}")
          send.(state, guid, %ServerPlayerHealthUpdate{unit_id: guid, health: 0, mask: @drown_mask})
          {put_in(state.entities[guid].health, 0), [guid | drowned]}
        else
          {state, drowned}
        end
      else
        _ -> {state, drowned}
      end
    end)
  end

  defp packet(guid, value),
    do: %ServerEntityStatUpdateFloat{unit_id: guid, stat: @stat_breath, value: value}

  defp under_water?(world_id, {x, y, z}, info) do
    case Water.at(world_id, x, y, z) do
      {:water, _type, surface} -> surface - y > swim_depth(info) + @head
      nil -> false
    end
  end

  # Race.swimWaterDepth: 1.5 for the Granok, Draken, Mechari and Mordesh, 1.0 for the others.
  defp swim_depth(info) do
    case get_in(info, [:character, :race]) do
      race when race in [3, 5, 12, 16] -> 1.5
      _ -> 1.0
    end
  end
end
