defmodule BezgelorWorld.Scripts.DawngrazerStampedeTest do
  @moduledoc """
  The Everstar Grove's dawngrazer stampede never ran, so achievement 3500 "Hoofing It" ("You
  experienced a dawngrazer stampede", type 12) could not be had (`Scripts.DawngrazerStampede`).
  """
  use BezgelorWorld.ScriptCase, async: false

  alias BezgelorWorld.Scripts.DawngrazerStampede, as: Stampede

  @dawngrazer 36_165
  @hoofing_it 3500

  describe "the data" do
    test "the lanes are splines of the Everstar Grove, in two groups that start together" do
      for {_name, lanes, count} <- Stampede.routes() do
        assert count > length(lanes)

        starts =
          for id <- lanes do
            assert {:ok, %{world_id: 990}} = BezgelorData.Store.get_spline(id)
            points = Stampede.lane(id)
            assert length(points) > 20
            hd(points)
          end

        assert Enum.all?(starts, &(BezgelorWorld.Script.Context.distance(&1, hd(starts)) < 35.0))
      end

      assert Stampede.length_of(Stampede.lane(13_732)) |> round() == 292
    end

    test "the spells and the achievement are those of the client data" do
      assert {:ok, %{achievementTypeId: 12, worldZoneId: 1414}} =
               BezgelorData.Store.get_achievement(@hoofing_it)

      for id <- [33_658, 33_659, 34_052], do: assert({:ok, _} = BezgelorData.get_spell(id))
      assert Stampede.trample_cooldown_ms() == 4_000

      assert Stampede.run_speed() == 12.0
    end

    test "a runner runs over a player beside it, not one on a ledge above or a few steps away" do
      assert Stampede.trample?({0.0, 0.0, 0.0}, {1.5, 0.5, 1.5})
      refute Stampede.trample?({0.0, 0.0, 0.0}, {1.5, 6.0, 1.5})
      refute Stampede.trample?({0.0, 0.0, 0.0}, {3.0, 0.0, 0.0})
    end
  end

  describe "in the Everstar Grove" do
    setup do
      zone =
        start_zone(
          world_id: 990,
          instance_id: 907_000 + System.unique_integer([:positive]),
          scripts: [{:map, :all, Stampede, nil}]
        )

      {:ok, zone: zone}
    end

    defp player(zone, at) do
      id = 9_304_000 + System.unique_integer([:positive])
      {:ok, _} = Registry.register(BezgelorWorld.Progress.Registry, id, nil)

      guid =
        enter(zone, connection(),
          id: id,
          position: at,
          health: 100_000,
          character: [level: 10, world_zone_id: 1414]
        )

      _ = collect_packets(300)
      guid
    end

    defp runners(zone), do: creatures_of(zone, @dawngrazer, {-470.0, -940.0, -3050.0}, 200.0)

    test "a player on the pass is run over by the herd and gets Hoofing It", %{zone: zone} do
      at = Enum.at(Stampede.lane(13_732), 4)
      guid = player(zone, at)
      before = length(runners(zone))

      trigger(zone, "DawngrazerStampede", :on_timer, [{:check, :tender_choshi_pass}, nil])
      assert eventually(fn -> length(runners(zone)) > before end, 3_000)

      assert_receive {:progress, {:scripted_grant, @hoofing_it}}, 15_000

      assert Enum.any?(
               actions(zone),
               &match?({"DawngrazerStampede", {:award, ^guid, @hoofing_it}}, &1)
             )

      # The runner that ran the player over knocks them down (Spell4 33659).
      assert Enum.any?(
               actions(zone),
               &match?(
                 {"DawngrazerStampede", {:apply_aura, ^guid, 33_659, runner}}
                 when is_integer(runner),
                 &1
               )
             )

      assert Enum.any?(
               actions(zone),
               &match?({"DawngrazerStampede", {:apply_aura, {:spawned, _}, 33_658}}, &1)
             )
    end

    test "nobody near the path: no herd runs", %{zone: zone} do
      _guid = player(zone, {-200.0, -1000.0, -3700.0})
      before = length(runners(zone))

      trigger(zone, "DawngrazerStampede", :on_timer, [{:check, :tender_choshi_pass}, nil])
      Process.sleep(1_500)
      assert length(runners(zone)) == before
    end

    test "a runner leaves at the end of its lane", %{zone: zone} do
      _guid = player(zone, Enum.at(Stampede.lane(13_732), 20))
      before = length(runners(zone))

      trigger(zone, "DawngrazerStampede", :on_timer, [{:set_off, :tender_choshi_pass, 0}, nil])
      assert eventually(fn -> length(runners(zone)) == before + 1 end, 3_000)

      trigger(zone, "DawngrazerStampede", :on_timer, [
        {:gone, {:stampede, :tender_choshi_pass, 0}},
        nil
      ])

      assert eventually(fn -> length(runners(zone)) == before end, 3_000)
    end
  end
end
