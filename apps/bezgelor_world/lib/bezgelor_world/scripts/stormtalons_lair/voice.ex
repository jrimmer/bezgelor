defmodule BezgelorWorld.Scripts.StormtalonsLair.Voice do
  @moduledoc """
  The voiced lines of the three bosses of Stormtalon's Lair, by moment: LocalizedText rows whose soundEventId is
  a `Play_BossVO_<Boss>_<Moment>_NN` SoundEvent. The SoundEvent's name says when the line is said (Encounter
  Introduction, Channel Phase Start, Channeler Killed, Thunder Cross, Static Wave Start, ...); saying the text
  (`{:speak, :self, ids}`, ServerStoryTextUnit) makes the client play the voice.

  `line(boss, moment)` gives the action; Stormtalon's moments have two sets of rows (430xxx and 438xxx, the
  same voices), both kept.
  """

  @lines %{
    blade_wind: %{
      introduction: [341_800, 429_234],
      taunt: [329_892, 331_221, 331_222, 331_223, 430_096],
      channel_start: [534_463, 534_464, 534_465, 534_466, 534_467],
      channel_end: [534_458, 534_459, 534_460, 534_461, 534_462],
      channeler_killed: [534_468, 534_469, 534_470, 534_471, 534_472],
      thunder_cross: [534_481, 534_482, 534_483, 534_484, 534_485],
      electrostatic_pulse: [534_452, 534_453, 534_454, 534_455, 534_456],
      kill: [430_064, 430_069, 430_071],
      death: [430_063, 430_066, 430_067, 430_068]
    },
    aethros: %{
      introduction: [430_311],
      gauntlet_intro: [430_263],
      gauntlet_75: [430_258, 430_259, 430_260],
      gauntlet_50: [430_255, 430_256, 430_257],
      gauntlet_25: [430_242, 430_243, 430_244],
      gauntlet_success: [430_247, 430_248, 430_249, 430_250, 430_251],
      gauntlet_interrupted: [430_212, 430_213, 430_214, 430_215, 430_216],
      air_shift: [430_217, 430_218, 430_219, 430_220, 430_221],
      torrent: [430_237, 430_238, 430_239, 430_240, 430_241],
      kill: [430_076, 430_077, 430_078, 430_079],
      death: [430_072, 430_073, 430_074, 430_075]
    },
    stormtalon: %{
      static_wave_start: [430_268, 430_269, 430_270, 430_271, 430_272, 438_395, 438_396, 438_397, 438_398, 438_399],
      static_wave_success: [430_273, 430_274, 430_275, 430_276, 430_277, 438_390, 438_391, 438_392, 438_393, 438_394],
      static_wave_interrupted: [430_278, 430_279, 430_280, 430_281, 438_385, 438_386, 438_387, 438_388],
      lightning_rod: [430_294, 430_295, 430_296, 430_297, 430_298, 438_380, 438_381, 438_382, 438_383, 438_384],
      lightning_storm: [430_301, 430_302, 430_303, 430_304, 430_305, 438_375, 438_376, 438_377, 438_378, 438_379],
      kill: [430_084, 430_085, 430_086, 430_087],
      death: [430_080, 430_081, 430_082, 430_083]
    }
  }

  @doc "The LocalizedText ids of a boss's moment."
  def ids(boss, moment), do: get_in(@lines, [boss, moment]) || []

  @doc "The action that says one of a boss's lines for `moment` (its voice plays)."
  def line(boss, moment), do: {:speak, :self, ids(boss, moment)}
end
