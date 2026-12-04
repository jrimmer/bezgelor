# The reward tracks (Cosmic Rewards, challenge and contract tracks), the reward
# rotations and the daily login reward. Layouts are the client's own (decompiled
# unpack functions 0x14008fcb0 .. 0x140080810) and agree with NexusForever's
# models, bit-packed with no alignment. See docs/research/2026-10-12-storefront.md.

defmodule BezgelorProtocol.Packets.World.RewardTrackData do
  @moduledoc false
  # One RewardTrack as ServerRewardTrackAdd and ServerRewardTracksReload write it:
  # track id u14, points earned u32, claimed bits (32 raw bits, bit i = reward point i
  # claimed), reward count u32, unlocked u32, the reward row ids (u32 each), active bit.
  alias BezgelorProtocol.PacketWriter

  def write(writer, track) do
    ids = Map.get(track, :reward_ids, [])

    writer
    |> PacketWriter.write_bits(track.track_id, 14)
    |> PacketWriter.write_uint32(Map.get(track, :points, 0))
    |> PacketWriter.write_bits(Map.get(track, :claimed, 0), 32)
    |> PacketWriter.write_uint32(length(ids))
    |> PacketWriter.write_uint32(Map.get(track, :unlocked, 0))
    |> then(fn w -> Enum.reduce(ids, w, &PacketWriter.write_uint32(&2, &1)) end)
    |> PacketWriter.write_bits(if(Map.get(track, :active, false), do: 1, else: 0), 1)
  end
end

defmodule BezgelorProtocol.Packets.World.ServerRewardTrackAdd do
  @moduledoc "ServerRewardTrackAdd (0x07CD): one reward track the character now has (Lua event `RewardTracksLoaded`/`RewardTrackActive`)."
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.Packets.World.RewardTrackData

  defstruct track: %{track_id: 0}

  @impl true
  def opcode, do: :server_reward_track_add

  @impl true
  def write(%__MODULE__{track: track}, writer), do: {:ok, RewardTrackData.write(writer, track)}
end

defmodule BezgelorProtocol.Packets.World.ServerRewardTracksReload do
  @moduledoc """
  ServerRewardTracksReload (0x07D3): replaces every reward track the client
  holds (fires `RewardTracksLoaded`). Sent at world entry.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.RewardTrackData

  defstruct tracks: []

  @impl true
  def opcode, do: :server_reward_tracks_reload

  @impl true
  def write(%__MODULE__{tracks: tracks}, writer) do
    writer = PacketWriter.write_uint32(writer, length(tracks))
    {:ok, Enum.reduce(tracks, writer, &RewardTrackData.write(&2, &1))}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerRewardTrackUpdate do
  @moduledoc """
  ServerRewardTrackUpdate (0x07D5): a track's progress changed (`RewardTrackUpdated`):
  track id u14, points u32, claimed bits u32, unlocked u32, active bit.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct track_id: 0, points: 0, claimed: 0, unlocked: 0, active: false

  @impl true
  def opcode, do: :server_reward_track_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_bits(p.track_id, 14)
     |> PacketWriter.write_uint32(p.points)
     |> PacketWriter.write_bits(p.claimed, 32)
     |> PacketWriter.write_uint32(p.unlocked)
     |> PacketWriter.write_bits(if(p.active, do: 1, else: 0), 1)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerRewardTrackRemove do
  @moduledoc "ServerRewardTrackRemove (0x07D0): a track id (u14); 0 removes every track."
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct track_id: 0

  @impl true
  def opcode, do: :server_reward_track_remove

  @impl true
  def write(%__MODULE__{track_id: id}, writer), do: {:ok, PacketWriter.write_bits(writer, id, 14)}
end

defmodule BezgelorProtocol.Packets.World.RewardRotationLocked do
  @moduledoc false
  # LockedReward: content type u3, content id u32, reward id u32, reward type u8, granted flags u32.
  alias BezgelorProtocol.PacketWriter

  def write(writer, r) do
    writer
    |> PacketWriter.write_bits(r.content_type, 3)
    |> PacketWriter.write_uint32(r.content_id)
    |> PacketWriter.write_uint32(r.reward_id)
    |> PacketWriter.write_bits(r.reward_type, 8)
    |> PacketWriter.write_uint32(Map.get(r, :flags, 0))
  end
end

defmodule BezgelorProtocol.Packets.World.ServerRewardRotations do
  @moduledoc """
  ServerRewardRotations (0x07CA): the rotating bonus rewards of content (the
  answer to `ClientRewardRotationsRequestUpdate`): count u32, then per rotation
  rotation id u32, content id u14, expiry in days f32, reward type u8, reward id u32.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct rotations: []

  @impl true
  def opcode, do: :server_reward_rotations

  @impl true
  def write(%__MODULE__{rotations: rotations}, writer) do
    writer = PacketWriter.write_uint32(writer, length(rotations))

    {:ok,
     Enum.reduce(rotations, writer, fn r, w ->
       w
       |> PacketWriter.write_uint32(r.rotation_id)
       |> PacketWriter.write_bits(r.content_id, 14)
       |> PacketWriter.write_float32(r.expires_in_days / 1)
       |> PacketWriter.write_bits(r.reward_type, 8)
       |> PacketWriter.write_uint32(r.reward_id)
     end)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerRewardRotationLockedList do
  @moduledoc "ServerRewardRotationLockedList (0x07C8): count u32 and that many locked rewards."
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.RewardRotationLocked

  defstruct rewards: []

  @impl true
  def opcode, do: :server_reward_rotation_locked_list

  @impl true
  def write(%__MODULE__{rewards: rewards}, writer) do
    writer = PacketWriter.write_uint32(writer, length(rewards))
    {:ok, Enum.reduce(rewards, writer, &RewardRotationLocked.write(&2, &1))}
  end
end

for {name, opcode, op_name} <- [
      {ServerRewardRotationLockedAdd, :server_reward_rotation_locked_add, "0x07CB"},
      {ServerRewardRotationLockedUpdate, :server_reward_rotation_locked_update, "0x07C9"},
      {ServerRewardRotationLockedRemove, :server_reward_rotation_locked_remove, "0x07C7"}
    ] do
  defmodule Module.concat(BezgelorProtocol.Packets.World, name) do
    @moduledoc "#{inspect(name)} (#{op_name}): one locked reward (content type u3, content id u32, reward id u32, reward type u8, flags u32)."
    @behaviour BezgelorProtocol.Packet.Writable

    alias BezgelorProtocol.Packets.World.RewardRotationLocked

    defstruct reward: %{content_type: 0, content_id: 0, reward_id: 0, reward_type: 0}

    @opcode opcode

    @impl true
    def opcode, do: @opcode

    @impl true
    def write(%{reward: reward}, writer), do: {:ok, RewardRotationLocked.write(writer, reward)}
  end
end

defmodule BezgelorProtocol.Packets.World.ServerDailyLoginUpdate do
  @moduledoc """
  ServerDailyLoginUpdate (0x096E): the account's daily login state (Lua event
  `DailyLoginUpdate`, fields `nLoginDaysTotal`, `nRewardsAvailable`,
  `ePremiumKeyStatus`). Seven fields, decompiled 0x140080810: five u32, a float
  and a 3-bit key status.

  The u32 positions (NexusForever calls them LoginDaysTotal, Unknown1,
  CurrentLoginDays, Unknown2, NextDailyRewardNotifyTime): `login_days_total`,
  `streak_days` (our reading; nothing in the UI reads it), `claimed_days`,
  `milestone_days` (the days until the next milestone: unused by the UI, 0),
  `next_notify_ms` (milliseconds until the next reward is claimable).

  Position 2 is the number of login days **already claimed**, not the number
  waiting. The client stores the fields at +0x180, +0x184, +0x188, +0x18c of its
  account state (0x140005540) and never reads a count of waiting rewards from the
  message: `nRewardsAvailable`, `GetDailyLoginRewardsAvailable` (0x1404e65a0)
  and `RequestDailyLoginRewards` (0x1400070f0) all list the DailyLoginReward rows
  from day `claimed + 1` to day `login_days_total` (0x1403e0840, empty when the
  first is past the second). The request is sent only when that list is not
  empty (or the key status is Available), so sending the waiting count here made
  the list empty whenever nothing had been claimed yet, and the Claim button did
  nothing.

  `next_key_days` is the days until the next premium lockbox key; `key_status` is
  PremiumLockboxKeyStatus: 0 Unknown, 1 PremiumRequired, 2 InAccountInventory,
  3 OnCooldown, 4 Available, 5 Disabled.
  """
  @behaviour BezgelorProtocol.Packet.Writable

  alias BezgelorProtocol.PacketWriter

  defstruct login_days_total: 0,
            streak_days: 0,
            claimed_days: 0,
            milestone_days: 0,
            next_notify_ms: 0,
            next_key_days: 0.0,
            key_status: 5

  @impl true
  def opcode, do: :server_daily_login_update

  @impl true
  def write(%__MODULE__{} = p, writer) do
    {:ok,
     writer
     |> PacketWriter.write_uint32(p.login_days_total)
     |> PacketWriter.write_uint32(p.streak_days)
     |> PacketWriter.write_uint32(p.claimed_days)
     |> PacketWriter.write_uint32(p.milestone_days)
     |> PacketWriter.write_uint32(p.next_notify_ms)
     |> PacketWriter.write_float32(p.next_key_days / 1)
     |> PacketWriter.write_bits(p.key_status, 3)}
  end
end

defmodule BezgelorProtocol.Packets.World.ClientReward do
  @moduledoc """
  Readers for the client's reward messages (their pack functions).

  | Opcode | Message | Fields |
  |---|---|---|
  | 0x07CE | ClientRewardTrackClaimRewardPoint | RewardTrackRewards id u14, choice index u32 |
  | 0x07CF | ClientRewardTrackChooseTrack | track id u14 |
  | 0x07CC | ClientRewardRotationsRequestUpdate | content type u32 |
  | 0x078F | ClientDailyLoginRewardsRequest | nothing |
  """

  alias BezgelorProtocol.PacketReader

  @spec read(atom(), binary()) :: {:ok, map()} | {:error, term()}
  def read(opcode, payload), do: do_read(opcode, PacketReader.new(payload))

  defp do_read(:client_reward_track_claim_reward_point, r) do
    with {:ok, id, r} <- PacketReader.read_bits(r, 14),
         {:ok, choice, _r} <- PacketReader.read_bits(r, 32),
         do: {:ok, %{rewards_id: id, choice: choice}}
  end

  defp do_read(:client_reward_track_choose_track, r) do
    with {:ok, id, _r} <- PacketReader.read_bits(r, 14), do: {:ok, %{track_id: id}}
  end

  defp do_read(:client_reward_rotations_request_update, r) do
    with {:ok, type, _r} <- PacketReader.read_bits(r, 32), do: {:ok, %{content_type: type}}
  end

  defp do_read(:client_daily_login_rewards_request, _r), do: {:ok, %{}}
  defp do_read(opcode, _r), do: {:error, {:unknown_reward_message, opcode}}
end
