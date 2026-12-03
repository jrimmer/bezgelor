defmodule BezgelorWorld.Handler.RewardHandler do
  @moduledoc """
  The reward messages (`BezgelorWorld.Rewards`). Handlers aren't told their opcode, so each
  message has its own module, registered in `BezgelorWorld.HandlerRegistration`:

    * `Claim` - ClientRewardTrackClaimRewardPoint (0x07CE)
    * `Choose` - ClientRewardTrackChooseTrack (0x07CF)
    * `RotationsRequest` - ClientRewardRotationsRequestUpdate (0x07CC): answered with the
      rotations on offer, see `BezgelorWorld.Rewards.Rotations`
    * `DailyRequest` - ClientDailyLoginRewardsRequest (0x078F)
  """

  defmodule Claim do
    @moduledoc false
    @behaviour BezgelorProtocol.Handler

    alias BezgelorProtocol.Packets.World.ClientReward
    alias BezgelorWorld.Appearance.Session
    alias BezgelorWorld.Rewards.Tracks

    @impl true
    def handle(payload, state) do
      Session.run(:client_reward_track_claim_reward_point, ClientReward, payload, state, fn ctx, %{rewards_id: id, choice: choice} ->
        Tracks.claim(ctx, id, choice)
      end)
    end
  end

  defmodule Choose do
    @moduledoc false
    @behaviour BezgelorProtocol.Handler

    alias BezgelorProtocol.Packets.World.ClientReward
    alias BezgelorWorld.Appearance.Session
    alias BezgelorWorld.Rewards.Tracks

    @impl true
    def handle(payload, state) do
      Session.run(:client_reward_track_choose_track, ClientReward, payload, state, fn ctx, %{track_id: id} ->
        Tracks.choose(ctx, id)
      end)
    end
  end

  defmodule RotationsRequest do
    @moduledoc false
    @behaviour BezgelorProtocol.Handler

    alias BezgelorProtocol.Packets.World.ClientReward
    alias BezgelorWorld.Appearance.Session
    alias BezgelorWorld.Rewards.Rotations

    @impl true
    def handle(payload, state) do
      Session.run(:client_reward_rotations_request_update, ClientReward, payload, state, fn ctx, %{content_type: type} ->
        {Rotations.packets(ctx, type), []}
      end)
    end
  end

  defmodule DailyRequest do
    @moduledoc false
    @behaviour BezgelorProtocol.Handler

    alias BezgelorProtocol.Packets.World.ClientReward
    alias BezgelorWorld.Appearance.Session
    alias BezgelorWorld.Rewards.DailyLogin

    @impl true
    def handle(payload, state) do
      Session.run(:client_daily_login_rewards_request, ClientReward, payload, state, fn ctx, _message ->
        DailyLogin.claim(ctx)
      end)
    end
  end
end
