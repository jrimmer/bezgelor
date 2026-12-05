defmodule BezgelorWorld.Scripts.WarplotPlugAbilities do
  @moduledoc """
  The Warplot plugs' abilities (HousingWarplotPlugInfo.spell4IdAbility00..11, on the Warplot ability bar): the
  104 that cost Nano-Paks (Spell4 innateCostType 23, PublicResource2, 375 to 1,075 each). The spell itself runs
  as any other; its cost comes out of the team's Nano-Pak pool, which the match's map script keeps
  (`BezgelorWorld.Scripts.WarplotMatch`, signal `:ability_cost`).

  The list is the tables' (HousingWarplotPlugInfo rows' abilities whose Spell4 costs vital 23).
  """
  use BezgelorWorld.Script,
    spell: [
      40_557, 40_615, 44_121, 44_122, 46_290, 46_517, 46_612, 46_613, 46_679, 46_680, 46_681, 46_682, 46_683,
      46_684, 46_685, 46_686, 52_304, 52_305, 53_020, 53_023, 53_202, 53_203, 53_204, 53_205, 53_207, 53_208,
      53_210, 53_211, 53_212, 53_213, 53_214, 53_215, 53_744, 53_745, 53_746, 53_747, 53_748, 53_749, 53_750,
      53_751, 53_752, 53_753, 53_755, 53_756, 53_757, 53_758, 53_759, 53_760, 53_761, 53_762, 53_763, 53_764,
      53_765, 53_766, 53_767, 53_768, 54_510, 54_511, 54_512, 54_513, 54_514, 54_515, 54_516, 54_519, 54_521,
      54_523, 54_524, 54_525, 54_526, 54_527, 54_528, 56_379, 56_380, 56_441, 56_456, 56_457, 56_460, 56_461,
      56_462, 56_463, 56_464, 56_465, 56_560, 56_561, 56_562, 56_563, 56_565, 56_566, 56_567, 56_568, 56_569,
      56_570, 56_571, 56_572, 56_573, 56_574, 56_575, 56_576, 62_962, 62_963, 63_077, 63_078, 63_079, 63_080
    ]

  @impl true
  def on_cast(player, spell4_id, _targets, _ctx),
    do: [{:signal, :map, :ability_cost, %{player: player, spell4_id: spell4_id}}]
end
