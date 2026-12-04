defmodule BezgelorProtocol.ClientOracle.StoreRewardPacketsTest do
  @moduledoc """
  The storefront, reward track, reward rotation and daily login packets, checked
  against the client's parser: each is accepted whole and rejected when cut short.
  """
  use ExUnit.Case, async: true

  @moduletag :client_oracle

  alias BezgelorProtocol.ClientOracle

  alias BezgelorProtocol.Packets.World.{
    ServerDailyLoginUpdate,
    ServerRewardRotationLockedAdd,
    ServerRewardRotationLockedList,
    ServerRewardRotationLockedRemove,
    ServerRewardRotationLockedUpdate,
    ServerRewardRotations,
    ServerRewardTrackAdd,
    ServerRewardTrackRemove,
    ServerRewardTrackUpdate,
    ServerRewardTracksReload,
    ServerStoreCategories,
    ServerStoreError,
    ServerStoreFinalise,
    ServerStoreOffers,
    ServerStorePurchaseHistory,
    ServerStorePurchaseOfferResult
  }

  defp cut(payload), do: binary_part(payload, 0, byte_size(payload) - 1)

  defp check(opcode, module, packet) do
    payload = ClientOracle.encode(module, packet)
    assert :ok = ClientOracle.accepts?(opcode, payload)
    if payload != <<>>, do: assert({:error, _} = ClientOracle.accepts?(opcode, cut(payload)))
    payload
  end

  @offer %{
    id: 85,
    name: "Hoverboard (Flux)",
    description: "A designed offer",
    price_premium: 12.0,
    price_alternative: 1200.0,
    display_flags: 1,
    currency_data: [
      %{currency_id: 7, price: 12.0, discount_type: 0, discount_value: 0.0},
      %{currency_id: 6, price: 1200.0, discount_type: 1, discount_value: 25.0, discount_time_remaining: 86_400_000}
    ],
    items: [%{account_item_id: 85, amount: 1}]
  }

  describe "storefront" do
    test "ServerStoreOffers with offer groups, offers, prices and items" do
      check(:server_store_offers, ServerStoreOffers, %ServerStoreOffers{
        offer_groups: [
          %{
            id: 85,
            name: "Hoverboard (Flux)",
            description: "d",
            display_flags: 3,
            display_info_override: 12,
            offers: [@offer, %{@offer | id: 86, items: []}],
            categories: [{31, 1}, {5, 2}]
          },
          %{id: 2, name: "Empty", offers: [], categories: []}
        ]
      })
    end

    test "ServerStoreOffers empty" do
      check(:server_store_offers, ServerStoreOffers, %ServerStoreOffers{offer_groups: []})
    end

    test "ServerStoreCategories with the premium and alternative currency" do
      check(:server_store_categories, ServerStoreCategories, %ServerStoreCategories{
        categories: [
          %{name: "Mounts", description: "Ride", category_id: 31, parent_category_id: 0, index: 1, visible: true},
          %{name: "Pets", description: "", category_id: 78, parent_category_id: 0, index: 2, visible: false}
        ],
        real_currency: 1,
        currency_packages: [%{id: 1, name: "400 NCoin", count: 400, price: 4.0}]
      })
    end

    test "ServerStoreFinalise has no payload" do
      assert <<>> = check(:server_store_finalise, ServerStoreFinalise, %ServerStoreFinalise{})
    end

    test "ServerStoreError (5 bits)" do
      check(:server_store_error, ServerStoreError, %ServerStoreError{error: 2})
    end

    test "ServerStorePurchaseOfferResult (success bit and 5-bit reason)" do
      check(:server_store_purchase_offer_result, ServerStorePurchaseOfferResult, %ServerStorePurchaseOfferResult{})

      check(:server_store_purchase_offer_result, ServerStorePurchaseOfferResult, %ServerStorePurchaseOfferResult{
        success: false,
        reason: 17
      })
    end

    test "ServerStorePurchaseHistory" do
      check(:server_store_purchase_history, ServerStorePurchaseHistory, %ServerStorePurchaseHistory{
        purchases: [
          %{purchase_id: 1, offer_id: 85, currency_id: 7, price: 12.0, name: "Hoverboard (Flux)", timestamp: 1_700_000_000},
          %{purchase_id: 2, offer_id: 86, currency_id: 6, price: 0.0, name: "Pet", timestamp: 1_700_000_100, refunded: true}
        ]
      })

      check(:server_store_purchase_history, ServerStorePurchaseHistory, %ServerStorePurchaseHistory{})
    end
  end

  describe "reward tracks" do
    @track %{track_id: 9, points: 1200, claimed: 0b101, unlocked: 0b111, reward_ids: [276, 278, 279, 280], active: true}

    test "ServerRewardTrackAdd" do
      check(:server_reward_track_add, ServerRewardTrackAdd, %ServerRewardTrackAdd{track: @track})
      check(:server_reward_track_add, ServerRewardTrackAdd, %ServerRewardTrackAdd{track: %{track_id: 1}})
    end

    test "ServerRewardTracksReload" do
      check(:server_reward_tracks_reload, ServerRewardTracksReload, %ServerRewardTracksReload{
        tracks: [@track, %{@track | track_id: 15, reward_ids: [], active: false}]
      })

      check(:server_reward_tracks_reload, ServerRewardTracksReload, %ServerRewardTracksReload{})
    end

    test "ServerRewardTrackUpdate" do
      check(:server_reward_track_update, ServerRewardTrackUpdate, %ServerRewardTrackUpdate{
        track_id: 9,
        points: 800,
        claimed: 1,
        unlocked: 1,
        active: true
      })
    end

    test "ServerRewardTrackRemove" do
      check(:server_reward_track_remove, ServerRewardTrackRemove, %ServerRewardTrackRemove{track_id: 9})
    end
  end

  describe "reward rotations" do
    @locked %{content_type: 2, content_id: 5, reward_id: 7, reward_type: 1, flags: 3}

    test "ServerRewardRotations" do
      check(:server_reward_rotations, ServerRewardRotations, %ServerRewardRotations{
        rotations: [%{rotation_id: 5600, content_id: 12, expires_in_days: 3.5, reward_type: 1, reward_id: 9}]
      })

      check(:server_reward_rotations, ServerRewardRotations, %ServerRewardRotations{})
    end

    test "the locked reward messages" do
      check(:server_reward_rotation_locked_list, ServerRewardRotationLockedList, %ServerRewardRotationLockedList{
        rewards: [@locked, @locked]
      })

      check(:server_reward_rotation_locked_list, ServerRewardRotationLockedList, %ServerRewardRotationLockedList{})

      for {opcode, module} <- [
            {:server_reward_rotation_locked_add, ServerRewardRotationLockedAdd},
            {:server_reward_rotation_locked_update, ServerRewardRotationLockedUpdate},
            {:server_reward_rotation_locked_remove, ServerRewardRotationLockedRemove}
          ] do
        check(opcode, module, struct(module, reward: @locked))
      end
    end
  end

  describe "daily login" do
    test "ServerDailyLoginUpdate" do
      payload =
        check(:server_daily_login_update, ServerDailyLoginUpdate, %ServerDailyLoginUpdate{
          login_days_total: 12,
          streak_days: 3,
          claimed_days: 11,
          next_notify_ms: 3_600_000,
          next_key_days: 2.5,
          key_status: 4
        })

      # 5 u32, a float and 3 bits
      assert byte_size(payload) == 25
    end
  end
end
