defmodule BezgelorWorld.Combat.ExtricatePullTest do
  @moduledoc """
  Medic Extricate (Spell4Base 26433; tier 1 42241): "pull an ally to you". Its ForcedMove row
  (Spell4Effects type 3, dataBits00 9, on the telegraph's targets) pulls the ally to the Medic.
  GitHub #2618: the ally stayed where they were.
  """
  use BezgelorDb.DataCase

  import BezgelorWorld.CombatCase

  @medic_id 3_461
  @ally_id 3_462
  @extricate 42_241
  @origin {1_000.0, 10.0, 1_000.0}
  @yaw 1.5

  test "Extricate pulls the targeted ally to the Medic" do
    {zone, _world} = start_zone()
    ally_position = ahead(@origin, @yaw, 10.0)
    medic = enter_player(zone, @medic_id, class: 4, level: 50, position: @origin, yaw: @yaw)
    ally = enter_player(zone, @ally_id, class: 7, level: 50, position: ally_position)

    flush_sent()
    cast(zone, medic, {:spell4, @extricate}, ally)
    _ = collect(2_000, @medic_id)

    {ax, _, az} = player(zone, ally).position
    {mx, _, mz} = @origin
    assert :math.sqrt((ax - mx) * (ax - mx) + (az - mz) * (az - mz)) < 3.0
  end
end
