defmodule BezgelorWorld.Zone.FallDamageTest do
  use ExUnit.Case, async: false
  @moduletag :no_client_data

  alias BezgelorCore.Entity
  alias BezgelorWorld.Zone.FallDamage

  @guid 7

  setup do
    previous = Application.get_env(:bezgelor_world, :fall_damage)
    Application.put_env(:bezgelor_world, :fall_damage, :on)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:bezgelor_world, :fall_damage, previous),
        else: Application.delete_env(:bezgelor_world, :fall_damage)
    end)
  end

  defp state(info \\ %{}) do
    %{
      zone_id: 51,
      entities: %{@guid => %Entity{guid: @guid, type: :player, health: 1000, max_health: 1000}},
      player_info: %{@guid => info}
    }
  end

  # A 40 m free fall onto flat ground, a position every 200 ms.
  defp fall(state, between \\ fn state, _i -> state end) do
    [40.0, 39.6, 38.4, 36.4, 33.6, 30.0, 25.6, 20.4, 14.4, 7.6, 0.0]
    |> Enum.with_index()
    |> Enum.reduce(state, fn {y, i}, state ->
      state
      |> between.(i)
      |> FallDamage.moved(@guid, {0.0, y, 0.0}, i * 200, fn _, _ -> 0.0 end)
    end)
  end

  defp health(state), do: state.entities[@guid].health

  test "a fall takes health and leaves the player alive" do
    assert health(fall(state())) in 1..999
  end

  test "log mode (the default) and off take nothing" do
    for mode <- [:log, :off] do
      Application.put_env(:bezgelor_world, :fall_damage, mode)
      assert health(fall(state())) == 1000
    end

    Application.delete_env(:bezgelor_world, :fall_damage)
    assert FallDamage.mode() == :log
  end

  test "mounts, taxis, vehicles and platforms are exempt" do
    for info <- [%{mount: %{}}, %{taxi: %{}}, %{vehicle: %{}}, %{fall_platform: true}] do
      assert health(fall(state(info))) == 1000
    end
  end

  test "slow fall (79423's x0 falling damage and slow fall), jump and gravity auras are exempt" do
    for property <- [129, 130, 134, 180] do
      aura = %{modifier: %{property: property, percentage: 0.0}}
      assert health(fall(state(%{auras: %{1 => aura}}))) == 1000
    end
  end

  test "a buff that ends in mid-air still covers the fall" do
    aura = %{modifier: %{property: 180}}

    between = fn
      state, 5 -> put_in(state.player_info[@guid], Map.delete(state.player_info[@guid], :auras))
      state, _ -> state
    end

    assert health(fall(state(%{auras: %{1 => aura}}), between)) == 1000
  end

  test "a cast or a server move in mid-air covers the fall" do
    between = fn
      state, 5 -> FallDamage.exempt(state, @guid, 5 * 200)
      state, _ -> state
    end

    assert health(fall(state(), between)) == 1000
  end
end
