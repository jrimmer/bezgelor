defmodule BezgelorWorld.ChallengeUseCreaturesTest do
  @moduledoc """
  A General challenge with no target was read as "reach the indicator": Frantic Field Medicine (112,
  "Heal wounded roan or wounded humans in Crosswind Fields") ended at its indicator, and healing the
  wounded counted nothing. Jabbithole recorded the units such challenges counted
  (`challenge_creatures_reference.json`); their uses now count (`Challenge.use_creatures/1`).
  """
  use ExUnit.Case, async: false

  alias BezgelorWorld.Challenge

  @medicine 112
  @wounded_roan 17_071
  @mines 114
  @mine 16_718

  test "the challenges and the units they count" do
    assert 17_071 in Challenge.use_creatures(@medicine)
    assert Challenge.use_creatures(@mines) == [16_718, 50_947]
    assert %{type: 2, target: 0, use: [_ | _], touch: []} = Challenge.info(@medicine)
    assert Challenge.use_creatures(410) == []

    reference =
      Path.join(
        Application.app_dir(:bezgelor_data, "priv/data"),
        "challenge_creatures_reference.json"
      )
      |> File.read!()
      |> Jason.decode!()

    assert reference["provenance"] == "reference"

    for {id, %{"creatures" => ids}} <- reference["challenges"] do
      assert %{type: 2, target: 0, tiers: [count | _]} = Challenge.info(String.to_integer(id))
      assert count > 0

      for cid <- ids,
          do:
            assert(
              {:ok, %{spell4IdActivate00: spell}} = BezgelorData.Store.get_creature_full(cid)
            ) && spell > 0
    end
  end

  test "healing the wounded counts, other uses do not, and the tier completes it" do
    {s, _} = Challenge.unlock(%Challenge{}, @medicine, 0)
    {s, _} = Challenge.activate(s, @medicine, 1_000, %{force: true})
    count = Challenge.info(@medicine).tiers |> List.last()

    {s, _} = Challenge.event(s, {:activate, 99_999, []}, 1_500)
    {s, _} = Challenge.event(s, {:touch, @wounded_roan}, 1_600)
    assert s.active[@medicine].count == 0

    {s, out} =
      Enum.reduce(1..count, {s, []}, fn n, {s, _} ->
        Challenge.event(s, {:activate, @wounded_roan, []}, 2_000 + n)
      end)

    refute Map.has_key?(s.active, @medicine)
    assert Enum.any?(out, &match?({:reward, @medicine, _tiers, _gold}, &1))
  end

  test "reaching the indicator no longer completes Minefield Mayhem" do
    {s, _} = Challenge.unlock(%Challenge{}, @mines, 0)
    {s, _} = Challenge.activate(s, @mines, 1_000, %{force: true})
    {:ok, wl} = BezgelorData.get_world_location(Challenge.info(@mines).indicator)

    {s, _} =
      Challenge.tick(s, 2_000, %{
        zones: [Challenge.info(@mines).zone_id],
        position: {wl.position0, wl.position1, wl.position2}
      })

    assert s.active[@mines].count == 0
    {s, _} = Challenge.event(s, {:activate, @mine, []}, 2_500)
    assert s.active[@mines].count == 1
  end
end
