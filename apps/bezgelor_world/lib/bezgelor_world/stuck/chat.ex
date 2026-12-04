defmodule BezgelorWorld.Stuck.Chat do
  @moduledoc """
  The `/c stuck` chat command (docs/design/player-commands.md): glue between the chat handler and
  the zone (`BezgelorWorld.Zone.Instance.stuck_start/3`). Everyone can use it.

      /c stuck           ask to be moved to a safe place; stand still while the game counts down
      /c stuck cancel    change your mind
      /c stuck help      how it works

  The rules are `BezgelorWorld.Stuck`; the wait, the cancelling and the move are the zone's
  (`BezgelorWorld.Zone.CommandHooks`). The replies here are what a player reads; the zone says
  the rest (cancelled, moving) as system chat.
  """

  alias BezgelorWorld.Recall
  alias BezgelorWorld.Stuck
  alias BezgelorWorld.Zone.Instance, as: ZoneInstance

  @doc "The lines `/c stuck help` shows."
  @spec help() :: [String.t()]
  def help do
    [
      "Stuck in the scenery? Type /c stuck and stand still for #{div(Stuck.wait_ms(), 1000)} seconds.",
      "You are then moved to a safe place nearby. Moving or being hit cancels it; /c stuck cancel does too.",
      "It does not work in combat, or in an instance while anyone is fighting. You can use it once every #{div(Stuck.cooldown_ms(), 60_000)} minutes.",
      "In a dungeon or expedition it takes you to the start, and from the start out of the instance. /c leave takes you out at once.",
      "Tell us where it happened with /c bug: a place that traps players is a bug we want to fix."
    ]
  end

  @doc """
  Run `/c stuck <args>` for the player whose connection has `session` (its `session_data`).
  Returns the lines to show. `opts` (tests): `:zone` (the module with `stuck_start/3` and
  `stuck_cancel/2`), `:bind` (replaces the bind point lookup).
  """
  @spec run(String.t(), map(), keyword()) :: [String.t()]
  def run(text, session, opts \\ []) do
    case String.downcase(String.trim(text)) do
      word when word in ["help", "?"] -> help()
      "cancel" -> cancel(session, opts)
      _ -> start(session, opts)
    end
  end

  defp start(session, opts) do
    cond do
      not Map.get(session, :in_world, false) or session[:entity_guid] == nil ->
        ["You can only use /c stuck in the world."]

      Map.has_key?(session, :taxi_flight) ->
        ["You cannot use /c stuck on a taxi. Wait until you land."]

      session[:pending_teleport] ->
        ["You are already being moved. Wait a moment."]

      true ->
        bind = Keyword.get_lazy(opts, :bind, fn -> bind(session) end)

        case zone(opts).stuck_start(zone_key(session), session.entity_guid, %{bind: bind}) do
          {:ok, %{wait_ms: ms}} ->
            [
              "Hold still for #{div(ms, 1000)} seconds and you will be moved to a safe place.",
              "Moving or being hit cancels it. /c stuck cancel stops it."
            ]

          {:error, reason} ->
            [refusal(reason)]
        end
    end
  end

  defp cancel(session, opts) do
    if session[:entity_guid] && session[:world_id] do
      case zone(opts).stuck_cancel(zone_key(session), session.entity_guid) do
        # (the zone says "/c stuck cancelled." itself)
        :cancelled -> []
        :none -> ["There is nothing to cancel. Type /c stuck if you are stuck."]
      end
    else
      ["There is nothing to cancel."]
    end
  end

  @doc "The plain-language line for a refused `/c stuck`."
  @spec refusal(term()) :: String.t()
  def refusal(:dead), do: "You cannot use /c stuck while dead. Wake up first."
  def refusal(:already_waiting), do: "You are already waiting. Stand still, or type /c stuck cancel."
  def refusal(:combat), do: "You cannot use /c stuck in combat."
  def refusal(:encounter), do: "You cannot use /c stuck while anyone in this instance is fighting."
  def refusal(:pvp), do: "You cannot use /c stuck in a battleground."

  def refusal({:cooldown, ms}) do
    minutes = div(ms + 59_999, 60_000)
    "/c stuck is not ready yet. You can use it again in #{minutes} minute#{if minutes == 1, do: "", else: "s"}."
  end

  def refusal(_), do: "You cannot use /c stuck right now."

  @doc "The line for a refused Stuck window resurrect (`BezgelorWorld.Zone.UnstuckHooks`)."
  @spec death_refusal(term()) :: String.t()
  def death_refusal(:dead), do: "You cannot use the Stuck window's resurrect while dead."
  def death_refusal(:combat), do: "You cannot use the Stuck window's resurrect in combat."

  def death_refusal(:encounter),
    do: "You cannot use the Stuck window's resurrect while anyone in this instance is fighting."

  def death_refusal(:pvp), do: "You cannot use the Stuck window's resurrect in a battleground."
  def death_refusal(:hit), do: "You were hit, so the resurrect was cancelled."
  def death_refusal(_), do: "You cannot use the Stuck window's resurrect right now."

  defp zone(opts), do: Keyword.get(opts, :zone, ZoneInstance)
  defp zone_key(session), do: {session.world_id, session[:instance_id] || 1}

  # Where the bind point would take the player (the database is the connection's to read, not the zone's).
  defp bind(session) do
    case Recall.destination(session[:character_id]) do
      {:ok, location} -> location
      _ -> nil
    end
  rescue
    _ -> nil
  end
end
