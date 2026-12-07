defmodule BezgelorWorld.Zone.FallDamage do
  @moduledoc """
  Fall damage in a zone instance (`BezgelorCore.Fall`).

  `config :bezgelor_world, :fall_damage` is `:off`, `:log` (the default: each fall
  is logged with what it would cost, and nothing is taken) or `:on`.

  Exempt, for the fall under way and `@grace_ms` after: a mount, taxi or vehicle;
  a platform (lifts); a ghost; any aura on JumpHeight, GravityMultiplier,
  FallingDamageMultiplier or SlowFallMultiplier, whatever its value (slow falls,
  safe-fall buffs, jump boosts, speed pads and bounces); a cast of the player's
  own (leaps and dashes move the player); a move of the server's (Gate,
  knockbacks). Only a landing on terrain counts, so a world without terrain files,
  a building's floor, a bridge or water takes nothing. Damage never kills.
  """

  require Logger

  alias BezgelorCore.{Entity, Fall}
  alias BezgelorData.Collision
  alias BezgelorProtocol.Packets.World.{ServerCombatLog, ServerEntityHealthUpdate, ServerPlayerHealthUpdate}

  # UnitProperty2: JumpHeight, GravityMultiplier, FallingDamageMultiplier, SlowFallMultiplier.
  @fall_properties [129, 130, 134, 180]
  # UpdateHealthMask FallDamage.
  @mask 0x40
  @grace_ms 5_000

  @doc "The configured mode."
  @spec mode() :: :off | :log | :on
  def mode, do: Application.get_env(:bezgelor_world, :fall_damage, :log)

  @doc "No fall costs player `guid` anything for a while from `now`."
  @spec exempt(map(), non_neg_integer(), integer()) :: map()
  def exempt(state, guid, now \\ System.monotonic_time(:millisecond)) do
    case state.player_info do
      %{^guid => info} ->
        info = info |> Map.put(:fall_exempt_until, now + @grace_ms) |> Map.delete(:fall)
        put_in(state.player_info[guid], info)

      _ ->
        state
    end
  end

  @doc "The player says it stands on platform `unit_id` (0: on none)."
  @spec platform(map(), non_neg_integer(), non_neg_integer()) :: map()
  def platform(state, guid, unit_id) do
    case state.player_info do
      %{^guid => info} ->
        state = put_in(state.player_info[guid], Map.put(info, :fall_platform, unit_id != 0))
        exempt(state, guid)

      _ ->
        state
    end
  end

  @doc "The player moved to `position`. `ground` is `fn x, z -> height | nil end`."
  @spec moved(map(), non_neg_integer(), tuple(), integer(), (number(), number() -> number() | nil) | nil) :: map()
  def moved(state, guid, position, now \\ System.monotonic_time(:millisecond), ground \\ nil) do
    with mode when mode != :off <- mode(),
         %{^guid => info} <- state.player_info do
      cond do
        exempt_now?(info) ->
          exempt(state, guid, now)

        now < Map.get(info, :fall_exempt_until, now) ->
          state

        true ->
          # the terrain or a building / prop floor under the player (BezgelorData.Collision)
          {_px, py, _pz} = position
          ground = ground || fn x, z -> Collision.ground(state.zone_id, x, py, z) end
          {tracker, drop} = Fall.step(Map.get(info, :fall), position, now, ground)
          state = put_in(state.player_info[guid], Map.put(info, :fall, tracker))
          if drop, do: landed(state, guid, drop, mode), else: state
      end
    else
      _ -> state
    end
  end

  defp exempt_now?(info) do
    Enum.any?([:mount, :taxi, :vehicle, :ghost], &(Map.get(info, &1) != nil)) or
      Map.get(info, :fall_platform, false) or
      info |> Map.get(:auras, %{}) |> Enum.any?(&fall_aura?/1)
  end

  defp fall_aura?({_key, %{modifier: %{property: property}}}), do: property in @fall_properties
  defp fall_aura?(_), do: false

  defp landed(state, guid, drop, mode) do
    with %Entity{health: health, max_health: max_health} = entity
         when is_integer(health) and health > 0 and is_integer(max_health) <- state.entities[guid],
         amount when amount > 0 <- Fall.damage(drop, health, max_health) do
      Logger.info(
        "[Fall] player #{guid} world #{state.zone_id} fell #{Float.round(drop, 1)} m at " <>
          "#{inspect(entity.position)}: #{amount} of #{health} health (#{mode})"
      )

      if mode == :on, do: apply_damage(state, guid, entity, amount), else: state
    else
      _ -> state
    end
  end

  defp apply_damage(state, guid, entity, amount) do
    health = entity.health - amount

    for {other, %{connection: connection}} <- state.player_info, is_pid(connection) do
      if other == guid do
        send_packet(connection, %ServerPlayerHealthUpdate{unit_id: guid, health: health, mask: @mask})
        send_packet(connection, %ServerCombatLog{entry: {:falling_damage, %{unit_id: guid, amount: amount}}})
      else
        send_packet(connection, %ServerEntityHealthUpdate{unit_id: guid, health: health})
      end
    end

    put_in(state.entities[guid], %{entity | health: health})
  end

  defp send_packet(connection, %module{} = packet) do
    {:ok, writer} = module.write(packet, BezgelorProtocol.PacketWriter.new())

    BezgelorProtocol.Connection.send_packet(
      connection,
      module.opcode(),
      writer |> BezgelorProtocol.PacketWriter.flush_bits() |> BezgelorProtocol.PacketWriter.to_binary()
    )
  end
end
