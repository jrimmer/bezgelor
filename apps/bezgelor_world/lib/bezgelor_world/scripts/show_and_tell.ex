defmodule BezgelorWorld.Scripts.ShowAndTell do
  @moduledoc """
  "Show and Tell" (Quest2 4766, Galeras; issue #925): the two steps retail's server script ran, which
  our server lacked, so players stopped at the airman or at the return to Mesmer Radu.

  The quest's objectives, by index: 0 talk to Mesmer Radu (6637, Creature2 22274), 1 "Use Radu's
  illusions to learn the Captured Crimson Airman's greatest fear" (6583: type 5, data 0, TargetGroup
  6361 = the airman 17621, who has no activate spell), 2 "Use the Buzzbing Capture Device on a
  Honeysting buzzbing" (6606: the quest's item 12464, usable while 4766 is in the log, casts 26751 at a
  buzzbing of TargetGroup 4274 and counts as using it), 3 "Return the Captive Honeysting Buzzbing to
  Radu" (7525, TargetGroup 6360 = 22274), 4 "Listen to Radu" (7551, at his camp's marker).

    * **The illusions** (step 1). Spell4 26722 "Project Fears - Q4766 - Action Bar" sets action bar 138
      (ActionBarSet), whose four buttons are 26718-26721, "Threaten With Jabbits / Girrok / Buzzbing /
      Gronyx", each only a RavelSignal to retail's script. Nothing in the client tables grants the bar.
      Here a player on step 1 gets it when talking to Radu or coming near the airman
      (`Airman`, `Radu`), and loses it on walking away or when the step is done. Threatening the
      airman with a buzzbing (26720) within 20 m of him does the step: the next step captures a
      buzzbing, so it is his greatest fear. The other three threats do nothing.
    * **The return** (step 3). Radu offers no interaction once he has been talked to: his
      prerequisiteIdAnimState 7200 holds only while objective 0 is active (5720, 5719: IsObjectiveActive
      4766 index 0), so the step, credited by using him, could not be done (reports of "he cannot be
      talked to"). Retail's captive buzzbing followed the player and the script took it at Radu. Here
      coming back within 10 m of Radu with the buzzbing captured does the step (`Radu`); no captive
      follows the player.

  The ranges and the triggers are designed (docs/design/designed-values.md, Quests: "Show and Tell").
  """

  @quest 4766
  @airman 17_621
  @project_fears 26_722
  @threat_buzzbing 26_720
  @learn_fear 6583
  @return_buzzbing 7525

  # Designed: how near the airman a threat counts and the bar is given, and how near Radu the return counts.
  @airman_reach 20.0
  @radu_reach 10.0

  @doc false
  def quest, do: @quest
  def project_fears, do: @project_fears
  def airman, do: @airman
  def airman_reach, do: @airman_reach
  def radu_reach, do: @radu_reach
  def learn_fear, do: @learn_fear
  def return_buzzbing, do: @return_buzzbing
  def threat_buzzbing, do: @threat_buzzbing

  @doc "Is the player's open step of 4766 the one at index `index` (the steps before it done, it not)?"
  def open_step?(ctx, player, index) do
    with 1 <- BezgelorWorld.Script.Context.quest_state(ctx, player, @quest),
         progress when is_list(progress) <-
           BezgelorWorld.Script.Context.quest_objectives(ctx, player, @quest),
         true <- length(progress) > index do
      Enum.all?(Enum.take(progress, index), &(&1 >= 1)) and Enum.at(progress, index) == 0
    else
      _ -> false
    end
  end

  defmodule Airman do
    @moduledoc "The Captured Crimson Airman (17621): the illusions' bar near him (`BezgelorWorld.Scripts.ShowAndTell`)."
    use BezgelorWorld.Script, creature: 17_621, range: 20.0

    alias BezgelorWorld.Scripts.ShowAndTell

    @impl true
    def on_enter_range(%{guid: player}, ctx) do
      if ShowAndTell.open_step?(ctx, player, 1),
        do: [{:apply_aura, player, ShowAndTell.project_fears()}],
        else: :ok
    end

    # (whatever the quest's state: a player who abandoned the quest by the airman loses the bar too)
    @impl true
    def on_exit_range(%{guid: player}, _ctx),
      do: [{:remove_aura, player, ShowAndTell.project_fears()}]
  end

  defmodule Radu do
    @moduledoc "Mesmer Radu (22274): the illusions' bar when talked to, and the buzzbing's return (`BezgelorWorld.Scripts.ShowAndTell`)."
    use BezgelorWorld.Script, creature: 22_274, range: 10.0

    alias BezgelorWorld.Scripts.ShowAndTell

    # Talked to for step 0, or again on step 1: the bar (the player stands within the airman's reach,
    # so no range entry gives it).
    @impl true
    def on_activate(%{guid: player}, _unit, _kind, ctx) do
      if ShowAndTell.open_step?(ctx, player, 0) or ShowAndTell.open_step?(ctx, player, 1),
        do: [{:apply_aura, player, ShowAndTell.project_fears()}],
        else: :ok
    end

    @impl true
    def on_enter_range(%{guid: player}, ctx) do
      if ShowAndTell.open_step?(ctx, player, 3) do
        [
          {:advance_objective, player, ShowAndTell.return_buzzbing(), 1},
          {:log, :info, "[Script] Show and Tell: #{player} returned the buzzbing to Radu"}
        ]
      else
        :ok
      end
    end
  end

  defmodule Threats do
    @moduledoc "The illusions' threats, 26718-26721 (`BezgelorWorld.Scripts.ShowAndTell`): a buzzbing near the airman does step 1."
    use BezgelorWorld.Script, spell: [26_718, 26_719, 26_720, 26_721]

    alias BezgelorWorld.Script.Context
    alias BezgelorWorld.Scripts.ShowAndTell

    @impl true
    def on_cast(player, spell4_id, _targets, ctx) do
      with true <- spell4_id == ShowAndTell.threat_buzzbing(),
           true <- ShowAndTell.open_step?(ctx, player, 1),
           %{position: from} <- Context.player(ctx, player),
           true <- airman_near?(ctx, from) do
        [
          {:advance_objective, player, ShowAndTell.learn_fear(), 1},
          {:remove_aura, player, ShowAndTell.project_fears()},
          {:log, :info, "[Script] Show and Tell: #{player} learned the airman's greatest fear"}
        ]
      else
        _ -> :ok
      end
    end

    defp airman_near?(ctx, from) do
      ctx
      |> Context.creatures(ShowAndTell.airman())
      |> Enum.any?(&(Context.distance(&1.position, from) <= ShowAndTell.airman_reach()))
    end
  end
end
