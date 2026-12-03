# Other classes: cast methods, class resources, starting abilities

Status (2026-10-10): implemented on the `other classes` branch; every server
packet involved is oracle-tested, and a headless client logs in as each class
(level 6) and casts every level 1-6 ability at a yeti
(`apps/bezgelor_world/test/e2e/class_abilities_test.exs`). What needs the real
client is listed at the end (checklist).

Code: `Spell.Caster` (cast loop), `Spell.CastMethod` (schedules),
`Spell.Charges`, `Spell.Vital` (resources, costs), `Spell.SupportEffects`
(Heal, Absorption, ForcedMove, ...), `Spell.DesignedLinks`,
`Zone.PlayerResources` (per-player resources, absorbs), data
`Spell4Casting.json` (innate costs) and `SpellPhase.json`.

## Cast methods (Spell4Base.castMethod)

The client registers `Spell.CodeEnumCastMethod` in order (WildStar64.exe
0x1405e8230): Normal 0, Channeled 1, PressHold 2, ChanneledField 3, (UNUSED04)
4, ClientSideInteraction 5, RapidTap 6, ChargeRelease 7, Multiphase 8,
Transactional 9, Aura 10. The tables agree (RapidTap = "instant multi-tap"
Relentless Strikes/Psychic Frenzy/Shred, ChargeRelease = Charged Shot,
Multiphase = Quick Draw/Pulse Blast with SpellPhase rows, Channeled =
Electrocute). The earlier threshold note's "castMethod 6 multi-tap" is
RapidTap; "7 restarts its timer per tap" is ChargeRelease's stage timer;
"2 and 7 start a second timer" are PressHold and ChargeRelease.

How the client counts executions (ServerSpellGo), from the cast setup
(0x14053d1f0) and the SpellGo handler (0x14053e5a0):

* Channeled (and ChanneledField): (channelMaxTime - channelInitialDelay +
  channelPulseTime) / channelPulseTime pulses. It shows the cooldown after
  that many ServerSpellGo. Server: one execution per pulse at
  initialDelay + k * pulse, effects every pulse, cost every pulse ("per tick"
  in the client's cost tooltip), then ServerSpellFinish (0x14053e1b0 ends the
  cast with reason 8). Electrocute: 6 pulses, 500 ms apart, 8 Volatility each.
* Multiphase: one ServerSpellGo per SpellPhase row with the phase index in its
  Phase byte; each row's phaseDelay is after the previous one (they sum to
  the cast time: Quick Draw 0+366+200+200+234 = 1000). An effect runs in the
  phases whose bit its phaseFlags has; 0xFFFFFFFF = every phase (Shred's one
  damage row "3 times", Razor Storm's "3 times", Menacing Strike's 0x6
  "twice"). Phase flag 0x200 marks the phase that shows the cooldown.
  Server: the same, then ServerSpellFinish; costs on each phase that runs an
  effect (Runic Healing "16 Focus/tick" x4).
* Normal: one execution after the cast time, as before (no Finish, as
  NexusForever).

Movement: a Normal cast in its cast time is cancelled (NexusForever); a
channel or multiphase cast only if Spell4.propertyFlags has 0x40, the bit the
client's `Spell:IsMovingInterrupted` returns (0x1405ee7b0). Electrocute and
Particle Ejector have it; Runic Healing ("while stationary, healing
increased") and Quick Draw ("mobile fire") don't.
Corrected 2026-12-03: 0x1405ee7b0 reads a runtime word whose 0x40 is the
table's propertyFlags 0x200 (remap at 0x1405689b2); the table's 0x40 is
runtime 0x20, the cast queue's bit. Movement cancels a spell with 0x200, for
every cast method (`designed-values.md`, "Movement cancels only a Stationary
cast"). Electrocute and Particle Ejector have no 0x200: Mobile.

### ChargeRelease (Charged Shot, Vitality Burst)

Press: the root (34718) is cast (its Fluff effect is the charge-up) and a
threshold window opens (ServerSpellThresholdStart). Spell4Thresholds rows are
the stages; each row's thresholdDuration is the time from the previous stage
(Charged Shot 0, 1000, 1400 ms). At each stage the server sends
ServerSpellThresholdUpdate(stage index) (the client counts rows as stages for
castMethod 7 and restarts its stage timer on Update, 0x1403bea90).
Release (ClientCastSpell/ClientCastSpellContinuous with ButtonPressed = 0,
now forwarded by the handler to `Zone.Instance.release_spell/3`): the stage's
spell is cast (parent and root = the root spell, no global cooldown of its
own) and the window closes (ServerSpellThresholdClear with ProcessCooldown,
the root's cooldown starts). At thresholdTime (8200 ms) it fires by itself.
Presses while charging (continuous casting resends the held key) are ignored.
C1's ModifySpellCooldown (set to 0 x cooldown) clears the cooldown again
(ServerSpellCooldownStart with 0 ms), C2's sets 30% (3 s), as the tooltip says.

### Ability charges

Spell4 abilityChargeCount / abilityRechargeTime / abilityRechargeCount, as
NexusForever `CharacterSpell`: full on entry (ServerSpellAbilityCharges per
ability with charges), one used per player-started cast, SpellNoCharges
(0xB6) at 0, recharge timer while below the maximum. The packet carries the
Spell4Base id (NexusForever's ability item id); the client caps the count and
runs its own recharge display timer (0x1405a6c90). Concentrated Blade (Esper
4), Punish (Stalker 5). Charges reset on a zone change (not carried like
cooldowns).

## Class resources

A resource is one of the unit's slots 0..7 (`unit:GetResource(n)`; 7 is Dash):
slot n is Stat 2+n, capped by property ResourceMax_n (9+n). Vitals 5..11 are
Resource0..6 directly; class-specific vitals resolve through
Class.vitalEnumResource0n (the first slot naming that vital):

| Class | Resource (UI slot) | Vitals that name it | Max (property) | Start | Regen |
|---|---|---|---|---|---|
| Warrior | Kinetic Energy (1) | 6, Kinetic Cell 4 | 1000 (10) | 0 | none (drains, aura) |
| Engineer | Volatility (1) | 6, Volatility 26 | 100 (10) | 0 | none |
| Esper | Psi Points (1) | 6 | 5 (10) | 0 | none |
| Medic | Actuators (1) | 6, Actuator 18 | 4 (10) | 0 | none |
| Stalker | Suit Power (3) | 8, Suit Power 12 | 100 (12) | full | 3.5% of max/s (19 = 0.035, NexusForever) |
| Spellslinger | Spell Power (4) | 9, Spell Surge 19 | 100 (13) | full | 5%/s (20, designed) |
| Esper, Medic, Spellslinger | Focus | 15 | 1000 (BaseFocusPool 5, designed) | full | 1.1%/s (107/108 = 0.011) |

Focus: the client's `GetMaxFocus` reads property 5's value (unit property
array at +0x5c0, 8 bytes each; 5*8+4 = +0x5ec, 0x14064a810). No starting item
gives BaseFocusPool and NexusForever seeds none, so 1000 is a designed base
pool (level 1-6 costs: 16 to 152). Recovery uses UnitProperty2's defaults.

Costs: Spell4 innateCostType/innateCost (not in spells.json; extracted to
`Spell4Casting.json`). Checked when the cast starts (CastResult
CasterVitalCostResourceN for the slot, CasterVitalCostFocus 0xA7), spent when
it executes. EMM: innateCostEMMId > 0 spends up to that many more of the
vital; effects pick by the extra spent (emmComparison 0 = exactly emmValue,
1 = at least). Mind Burst (1 Psi Point + up to 4): rows 61993..61997 for 1..5
Psi Points; Reverie likewise. Spells without an EMM cost ignore emm fields
(Crush's proxy has emmValue 4).

Builders found at levels 1-6: Telekinetic Strike, Reap, Concentrated Blade,
Mind Over Body (+1 Psi, in combat); Flak Cannon (+5 Volatility per tick, in
combat), Pulse Blast (+15, designed link below); Atomize, Discharge/Emission
(Power Charge stacks, an aura); Punish (+30 Suit Power), Whiplash (+10).

InCombat prerequisites (type 28, NexusForever has no handler) are now
evaluated: the zone marks a player in combat while on a creature's threat
list. Flak Cannon's and Pulse Blast's Volatility and Mind Over Body's Psi
Point need it.

`!character resource <vital> <amount>` (GM) adds to a resource for testing.

## Effects

* Heal (10): NexusForever's damage formula (multiplier dataBits00, base
  dataBits01, SupportPower etc.), variance, crit; no mitigation. Friendly
  living players only (self or another player), capped at missing health.
  CombatLogHeal (type 12) and a Heal (damage type 4) effect result in
  ServerSpellGo. Periodic heal rows (HoT) are left to the aura framework.
* Absorption (29): same formula without crit; an absorb pool on the player
  (largest unexpired grant) for durationTime; damage takes from it first
  (combat log `absorption`, ServerSpellGo absorbed amount). CombatLogAbsorption
  (type 0) on grant. The buff icon / absorb bar needs ServerSpellBuffsAdd
  (aura framework).
* ForcedMove (3) on the caster (Gate): moves it dataBits02 (float, 20 m) along
  its facing (forward = (-sin yaw, -cos yaw), as telegraphs), height kept; the
  zone updates the position and sends ServerEntityCommand SetPosition (not
  server controlled) to everyone.
* ProxyRandomExclusive (96): weighted pick among (dataBits00/01, 02/03, ...):
  the Spellslinger auto-attack's Pistol Shot 1 / 2.
* ModifySpellCooldown (73) on the caster: dataBits01 Spell4Base, dataBits02
  mode (0: set to value x full cooldown; 2: add value ms), dataBits03 float.
* Fluff (17): listed in ServerSpellGo (NexusForever's empty handler), so the
  client plays its visuals.
* "Yourself or an ally" (Spell4TargetMechanic 4: Mind Over Body, Phantasmal
  Armor): the caster unless a friendly player is targeted.

Designed link: Pulse Blast's tooltip names effect 95337 of
"[Hidden] Engineer - Add 15 Volatility" (42148), which no table references;
it's cast when Pulse Blast's last phase executes (`Spell.DesignedLinks`).
Without it the Engineer's level 1 builder builds nothing.

## For the aura framework (main)

Main's aura framework (merged before this branch was rebased) already keeps
CCStateSet, UnitPropertyModifier and Fluff effects with a duration as auras
and runs Damage rows with a tickTime as DoTs (Ignite). Still open for the
starting abilities:
Proc (Stagger, Analyze Weakness, Psychic
Frenzy's focus add), SpellForceRemove (Quick Draw, Discharge, Emission,
Fissure, Atomize, Punish, Whiplash, Razor Storm, Flame Burst, Mind Burst),
HoT (Mending Probes: its Heal row has a tickTime; Spell.SupportEffects skips
periodic heals), periodic proxies (Volatile Injection's Volatility gain 78061,
Spectral Form's Psi generation), ModifyInterruptArmor (Phantasmal Armor),
ModifySpell (Reverie), ModifyAbilityCharges (Mind Burst's rune), SummonPet
(Artillerybot), effect 112 (Phantasmal Armor visual), 151 (Analyze Weakness),
Stealth (Stalker innate), Spell Surge (the Spellslinger innate toggles a
buff under which abilities use spell4IdMechanicAlternateSpell, costing 25
Spell Power), Power Charge stacks (Medic, aura 42569), Absorption's buff
display, Kinetic Energy / Volatility / Psi decay out of combat.

## Abilities, levels 1-6

| Lvl | Ability | Base/Spell4 | Method | Cost | Notes / left for auras |
|---|---|---|---|---|---|
| | **Engineer** | | | | |
| 1 | Pulse Blast | 26468/42276 | Multiphase | - | +15 Volatility (designed) |
| 1 | Electrocute | 25473/41276 | Channeled | 8 Volatility/pulse | |
| 1 | Zap | 25635/41438 | Normal | - | stun |
| 4 | Artillerybot | 27002/42814 | Normal | - | SummonPet |
| 5 | Volatile Injection | 25951/41756 | Normal | - | buffs, Volatility over time |
| 6 | Particle Ejector | 20628/34658 | Channeled | 5 Volatility/pulse | |
| 6 | Hyper Wave | 25472/41275 | Normal | - | CC, threat buff |
| 6 | Flak Cannon | 25623/41426 | Normal -> Channeled proxy | - | +5 Volatility/pulse |
| | **Esper** | | | | |
| 1 | Telekinetic Strike | 19102/32893 | Normal (1.25 s) | - | +1 Psi |
| 1 | Mind Burst | 19019/32809 | Normal | 1 Psi + up to 4 (EMM) | |
| 1 | Crush | 19022/32812 | Normal | - | knockdown |
| 4 | Concentrated Blade | 28756/44641 | Normal | - | 2 charges; +1 Psi |
| 5 | Reap | 19136/32936 | Normal | - | +1 Psi |
| 6 | Mind Over Body | 19030/32820 | Normal (1.25 s) | 22 Focus | heal, +1 Psi in combat |
| 6 | Phantasmal Armor | 19033/32823 | Normal | 149 Focus | absorb; interrupt armor |
| 6 | Reverie | 19218/33181 | Normal | 1 Psi + up to 4 more (EMM 7, pool 5), 89 Focus | group heal by Psi |
| | **Medic** | | | | |
| 1 | Discharge | 38201/58832 | Channeled | - | Power Charge stacks |
| 1 | Gamma Rays | 16322/29874 | Normal (1.25 s) | 2 Actuators | |
| 1 | Paralytic Surge | 26543/42352 | Normal | - | stun |
| 4 | Fissure | 26038/41843 | Normal -> Multiphase proxy | - | expose debuff |
| 5 | Atomize | 25692/41496 | Normal | - | +1 Actuator |
| 6 | Mending Probes | 25530/41333 | Normal | 1 Actuator, 73 Focus | HoT |
| 6 | Crisis Wave | 25579/41382 | Normal (1.25 s) | 2 Actuators, 152 Focus | heal |
| 6 | Emission | 38210/58841 | Channeled | 15 Focus/pulse | heal |
| | **Stalker** | | | | |
| 1 | Shred | 23148/38765 | RapidTap -> Multiphase | - | 3 hits a tap |
| 1 | Impale | 23161/38779 | Multiphase | 35 Suit Power | |
| 1 | Stagger | 23173/38791 | Normal -> Multiphase | - | stun |
| 4 | Analyze Weakness | 23183/38803 | Normal | - | debuff |
| 5 | Punish | 32336/48584 | Normal | - | 2 charges; +30 Suit Power below 35 |
| 6 | Whiplash | 23500/39157 | Normal -> Multiphase | - | +10 Suit Power |
| 6 | Frenzy | 23699/39366 | Channeled | 10 Suit Power/pulse | |
| 6 | Razor Storm | 23892/39561 | Multiphase | - | taunt |
| | **Spellslinger** | | | | |
| 1 | Quick Draw | 27638/43468 | Multiphase | - | |
| 1 | Charged Shot | 20684/34718 | ChargeRelease | - | C1/C2/C3 |
| 1 | Gate | 20325/34355 | Normal | - | blink 20 m; stun |
| 4 | Ignite | 20718/34756 | Normal (1 s) | - | DoT |
| 5 | Flame Burst | 30666/46690 | Normal | - | |
| 6 | Runes of Protection | 23441/39092 | Normal | 137 Focus | absorb |
| 6 | Vitality Burst | 23479/39132 | ChargeRelease | 61 Focus | heal |
| 6 | Runic Healing | 23012/38507 | Multiphase (2 s) | 16 Focus/phase | heal |

## Over the wire (headless client)

`class_abilities_test.exs` (run with `--include database`; ~30 min on a busy
machine, the oracle checks every packet; creature ServerEntityCommand traffic
is skipped, oracle-tested on its own) creates a level 6 character of each
class, tops up its resources with `!character resource` before each cast and
casts each level 1-6 ability at a yeti. All 40 start (ServerSpellStart) and
every packet passes the client's parser. Observed: Electrocute and Particle
Ejector 6 pulses + Finish, Flak Cannon 6 pulses of its proxy, Pulse Blast /
Quick Draw / Impale / Stagger / Shred / Fissure / Runic Healing phase Gos +
Finish, Charged Shot and Vitality Burst Start/Update/Clear, Concentrated
Blade and Punish charge packets, Gate's SetPosition, Focus / Suit Power /
Spell Power stat updates, heals as health updates and combat logs.

## Open questions (need the client)

1. Do channels and multiphase casts look right with a ServerSpellGo per
   pulse/phase and ServerSpellFinish (cast bar, animation, cooldown shown at
   the end)? Is the Phase byte the SpellPhase orderIndex (as assumed)?
2. Whiplash's tooltip says "twice", but each of its two slashes is a 3-phase
   spell with an every-phase damage row (6 hits as implemented); Shred and
   Razor Storm say "3 times" for the same shape. Count Whiplash's hits.
3. ChargeRelease: does the client send the release as ButtonPressed = 0
   (ClientCastSpell or ClientCastSpellContinuous)? Does the cast bar show the
   stages (tier marks) with ThresholdUpdate per stage? Does Charged Shot fire
   by itself at 8.2 s?
4. Gate: does the client move itself (from the ForcedMove effect in
   ServerSpellGo) or follow the SetPosition entity command? Any rubber-banding?
   (Answered from the client code: it moves itself from the ForcedMove effect and
   ignores ServerEntityCommand for the unit it controls; see
   docs/research/2026-10-13-leap-landing.md.)
5. Focus: does the Focus bar show 1000 (property 5) and refill? Spell Power
   and Suit Power bars: full on login, refilling after use?
6. Movement: can you move while casting Quick Draw / Runic Healing / Pulse
   Blast (not interrupted) and does moving stop Electrocute?
7. Ability charges: does Concentrated Blade show 2 charges and the recharge?
8. Heals: floating heal numbers and combat log lines (CombatLogHeal)?

## Client test checklist

Make a character of each class (any race), or use `!character level 6` after
creating one. GM commands are open on the dev server. Stand near the Northern
Wilds yetis; target one (they're neutral and fight back).

1. **Engineer** (level 1): Pulse Blast (key 1) at a yeti: a 1.25 s cast,
   damage on the yeti; after the first hit you're in combat and each later
   Pulse Blast fills the Volatility bar by 15. Electrocute (key 2) with
   Volatility: a 3 s channel, a damage tick every 0.5 s, 8 Volatility per
   tick; it stops when Volatility runs out and when you move. Report the cast
   bar and the bar's numbers. `!character resource 6 100` fills Volatility.
2. **Esper**: Telekinetic Strike gives a Psi Point (combo pip lights); Mind
   Burst with 1, 3, 5 points: damage grows, all points are spent. At level 4
   (`!character level 4`) Concentrated Blade: 2 charges shown, use both, the
   third press fails ("no charges"), one comes back after 12 s. At level 6:
   Mind Over Body heals you (no ally targeted) and costs 22 Focus; Phantasmal
   Armor's absorb soaks a yeti's hits (no buff icon yet). Check the Focus bar.
3. **Medic**: Discharge channels (3 ticks, 1.25 s); Gamma Rays costs 2
   Actuators (`!character resource 6 4`); Crisis Wave heals.
4. **Stalker**: Suit Power full on login; Impale costs 35 and it refills
   (3.5/s); Shred hits 3 times per tap and chains to its second tap; Punish
   (level 5) has 2 charges. Whiplash: count hits (2 or 6?).
5. **Spellslinger**: Quick Draw (1 s, two shots) while moving; Charged Shot:
   hold the key: tier marks fill (after 1 s and 2.4 s), release fires; a quick
   tap (C1) leaves no cooldown, a full charge a 10 s cooldown; holding past
   8.2 s fires by itself. Gate: you blink 20 m forward. Runic Healing heals 4
   times over 2 s (16 Focus each).
6. Report any "Unhandled network message" or disconnects, and how each cast
   bar / animation looks.
