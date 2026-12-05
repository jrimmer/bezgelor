defmodule BezgelorWorld.Handler.GameCommandHandler do
  @moduledoc """
  ClientGameCommand (0x0096): the client's GameCommand buttons (the recall
  menu's entries, the housing bar's Escape). NexusForever defines the message
  (ClientSpellCastUniqueId u32, AbilityItemIndex 4, LimitedActionSetId 4,
  TargetUnitId u32, Position) and has no handler.

  The recall menu's entries are GameCommand ids (the client's registration,
  `0x14070b2de`): BindPoint 0x12, House (GoToHouse) 0x13, EscapeHouse 0x14
  (the housing bar's content 20), Warplot 0x15, Illium 0x1c, Thayd 0x1d; each
  names a spell through GameFormula (778 GoToHouse: Spell4 38408; 801
  EscapeHouse: 41323). Which field carries the command id isn't settled
  (docs/research/2026-10-11-housing.md, open question): this reads the first
  u32 as the command when it is one of those ids (designed), starts the
  command's spell in the player's zone, and logs every message at info so the
  client test shows what arrives.

  A button of the floating bar a spell gave the player (`LimitedActionSetId` 7, FloatingSpellBar,
  `AbilityItemIndex` the button: each of the five buttons of the Soldier's Weapon Locker sent
  this, the Wildstarproject's NexusForever server logged) casts that button's spell
  (`BezgelorWorld.Zone.Instance.floating_bar_cast/4`).
  """
  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.PacketReader
  alias BezgelorWorld.Recall

  require Logger

  @bind_point 0x12
  @go_to_house 0x13
  @escape_house 0x14
  # ShortcutSet FloatingSpellBar
  @floating_spell_bar 7

  @impl true
  def handle(payload, state) do
    r = PacketReader.new(payload)

    with {:ok, first, r} <- PacketReader.read_bits(r, 32),
         {:ok, index, r} <- PacketReader.read_bits(r, 4),
         {:ok, set, r} <- PacketReader.read_bits(r, 4),
         {:ok, target, _r} <- PacketReader.read_bits(r, 32) do
      session = state.session_data

      Logger.info(
        "[GameCommand] #{session[:character_name]}: first #{first} (0x#{Integer.to_string(first, 16)}), " <>
          "index #{index}, set #{set}, target #{target}"
      )

      if set == @floating_spell_bar,
        do: floating_bar(session, index, target),
        else: command(first, session)

      {:ok, state}
    else
      {:error, reason} ->
        Logger.warning("[GameCommand] could not read: #{inspect(reason)}")
        {:ok, state}
    end
  end

  defp floating_bar(session, index, target) do
    with world_id when not is_nil(world_id) <- session[:world_id],
         guid when not is_nil(guid) <- session[:entity_guid] do
      zone = {world_id, session[:instance_id] || 1}
      BezgelorWorld.Zone.Instance.floating_bar_cast(zone, guid, index, target)
    end
  end

  defp command(@bind_point, session),
    do: started(session, Recall.start(session, :recall_bind, 0), :bind_point)

  defp command(@go_to_house, session), do: started(session, house(session), :go_to_house)

  defp command(@escape_house, session),
    do: started(session, Recall.cast_spell(session, escape_spell(), 0), :escape_house)

  defp command(_other, _session), do: :ok

  defp house(session) do
    case BezgelorWorld.Housing.house_destination(session[:character_id]) do
      {:ok, _} -> Recall.cast_spell(session, house_spell(), 0)
      error -> error
    end
  end

  defp started(session, result, what) do
    case result do
      :ok ->
        Logger.info("[GameCommand] #{session[:character_name]} #{what}")

      {:error, reason} ->
        Logger.warning("[GameCommand] #{session[:character_name]} #{what} refused: #{reason}")
    end
  end

  # GameFormula 778 / 801 dataint0.
  defp house_spell, do: formula(778, 38_408)
  defp escape_spell, do: formula(801, 41_323)

  defp formula(id, default) do
    case BezgelorData.Store.get_game_formula(id) do
      {:ok, %{dataint0: spell}} when is_integer(spell) and spell > 0 -> spell
      _ -> default
    end
  rescue
    _ -> default
  end
end
