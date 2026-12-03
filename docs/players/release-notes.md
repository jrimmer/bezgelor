<!-- Generated from apps/bezgelor_world/priv/release_notes.json by tools/release_notes.py. Do not edit by hand. -->

# Release notes

What changed in Bezgelor and in the Field Kit add-on, release by release, newest first. The Field
Kit's News tab and the `/c news` command in the game show the latest of these.

## 2026-12-03: 1.1.2: Casting on the move, the global cooldown, the way off Crimson Isle, challenges and the Megatech Warbot

### 🔧 Fixes

- Abilities the game calls Mobile, such as Discharge, Electrocute, Flak Cannon and Quantum Cascade, keep going while you move instead of stopping at your first step. (Community contribution)
- Casts the game calls Stationary, such as Gather Focus, Meditate, mount summons and many quest actions, stop when you walk away during them, as their tooltips say. Started on the run, they still go off if you stop within a second. (Community contribution)
- Abilities that are off the global cooldown no longer hold up your next ability by up to a second and a half. This covers every class's innate ability, such as Stance: Onslaught, and abilities such as Kick, Grapple, Crush and Urgency. (Community contribution)
- Last Resistance: the Ship Controls on the Megatech Station dock can now be used, so you can leave Crimson Isle for Deradune. If you already destroyed the Megatech Warbot, they work once you next enter another area of the island. (Reported by players)
- Challenges such as Arachnicide and Egg Smasher on Crimson Isle and Pilfering Pearls in Levian Bay now start by themselves when you walk into their area, unless they are on cooldown. (Reported by players)
- Crimson Isle: the Megatech Warbot that returns during The Last Resistance is level 6 again, like the first one, instead of a random level as high as 50. (Reported by players)

## 2026-12-02: 1.1.2: The mount key, held ability keys, Jumpshrooms, Max Health buffs, vendor buyback and character select in French

### 🔧 Fixes

- The mount key binding now summons your mount. Before, the key only dismounted, and the mount had to be summoned by clicking its button.
- Holding down an ability key now casts the ability again as soon as it is ready, and steps through multi-tap abilities such as Relentless Strikes, until you let go of the key.
- Algoroc: jumping through a Loftite Crystal on the Loftite Cliffs now lets you jump much higher for ten seconds, so you can scale the cliffs for Troublesome Tremors. (Reported by players)
- Celestion: landing on a Jumpshroom now makes you lighter and faster for a few seconds, so you can bounce high into the air. (Reported by players)
- Buffs that raise Max Health, such as tank stances and the Settler campfire buff, now let your health regenerate and heal to the full maximum on your character sheet, also after you change equipment or gain a level. (Community contribution)
- Opening a vendor no longer disconnects you when you sold items more than 30 minutes earlier and went back to character select in between. Each character now starts with an empty buyback list when it enters the world from character select. (Community contribution)
- The game no longer crashes at character select when it runs in French and the server shows a login notice there. (Community contribution)

## 2026-12-01: 1.1.1: Dice rolls, the Arboretum lift, the Camp Icefury fence door, and class and quest fixes

### ✨ New Features

- The /roll chat command works: /roll gives a number from 1 to 100, /roll 6 from 1 to 6 and /roll 5 10 from 5 to 10, and you and everyone in your group see the result, wherever they are. (Community contribution)

### ⬆️ Improvements

- Threat meter add-ons now receive the threat list of the creature you target. The game's own interface does not show it. (Community contribution)
- Which runes fit which slots, and which plant a farming node gives, no longer depend on the language of the server's game text. Nothing changes on a server that uses English text. (Community contribution)

### 🔧 Fixes

- Camp Icefury: the Barrier Control Panel now opens the fence door in front of the Dominion ships. The door stays open for ten minutes after each use. (Reported by players)
- The pit under the Arboretum lab now has the lift the original game had, so you can get out: stand on the platform on the pit floor, or at the lift's landing, and it carries you between the pit and the lab. (Reported by players)
- A Fiery Escape: the trapped Aurin in the Embertrees can now be spoken to, so they can be rescued. The same fix applies to other quests that ask you to talk to a named character. (Reported by players)
- Quests that end with a call on your communicator (Contact with Thayd, Tactical Demolitions, Scientific Method and others) can now be handed in from that call instead of being refused. (Reported by players)
- Stitched Together, Seeing is Believing, Out For Lunch and Rescue Exile Prisoners can be finished. Binding at a Transmat Terminal counts for quests that ask for it, and captives you are sent to free can no longer be hurt. (Reported by players)
- Elderoot in Everstar Grove now appears once, as his own tree, and talking to him completes Everything You Ever Wanted to Know. (Reported by players)
- Preceptor Alpha now waits at Mozyk Henge to take Positive Probability once Golthox is destroyed. (Reported by players)
- The cage doors of the Moodie pen in Grimveil Enclave now open when used, so Information Extraction can be done. (Reported by players)
- The Eldan teleporter at Star-Comm Station in Levian Bay now takes you into the Elder Vault every time you step on it, also after Enter the Station is done or when you come back later. (Reported by players)
- When you win a Need or Greed roll, your own roll now shows in the loot log, and a pass no longer shows as a roll of 0. (Reported by players)
- Creatures no longer drop retired items such as the old Sign of Air and Sign of Logic, or old leather, pelts and bones that no recipe uses; the current runecrafting signs drop at every level. (Reported by players)
- Crafted food now gives its buff after you finish eating. (Reported by players)
- The Stuck window's option to die and respawn now works like the /c stuck command: hold still for 10 seconds and you are moved to a safe place without dying. It can be used once every 5 minutes. (Reported by players)
- Accepting a resurrection from another player, such as a Medic's or an Esper's, works again.
- Scientists: the Scan button and key now make the scanbot scan your target. Before, they sent the scanbot away. (Reported by players)
- Stalkers: the game now knows when you are in stealth, so Analyze Weakness can be cast from stealth. (Reported by players)
- Espers and Engineers: clicking the basic attack quickly no longer makes it attack faster than its normal pace. (Reported by players)
- Sending money by mail without an item attached works again. Stand at a mailbox, as before. (Reported by players)
- Gear that binds when you pick it up can no longer be mailed, put up at the auction house or put in the guild bank, as in the retail game.
- A player's weapon trail and swing sound now play with the attack instead of a moment after it. (Community contribution)

## 2026-11-30: 1.1.0: Holotable, ways out that work, runes, salvage and shops

### ✨ New Features

- Holotable, a signed-in website page with maps of the game's instances, where you can move, add and remove creatures and propose your change on GitHub. (Suggested by players)

### ⬆️ Improvements

- You can buy rune slots up to the game's own limit. After placing a rune or buying a slot, close and reopen the Runecrafting window to see it.
- Settlers can light fire pits and their resource nodes stand on the ground, though some cannot be collected yet. Discoveries give loot, and Explorers path experience.
- Vendors now sell from the shop lists seen in the retail game.

### 🔧 Fixes

- Leaving the Northern Wilds: the ship controls at Camp Icefury now stand on the ground and take you on to Algoroc. The camp's fence door still does not open. (Reported by players)
- Teleports that did nothing now move you: the Levian Bay pad, the Portal to Celestion, the Exo-Lab doors, the Falkrin whirlwind, and travel steps in Lost in the Fog and The Last Resistance. (Reported by players)
- Quests that got stuck now work: Waking Elderoot can be handed in, The Serum is the Life can be accepted, and Spatial Anomaly can be finished. (Reported by players)
- Characters you need for a quest now stand where your map points, so you can find them and turn the quest in. (Reported by players)
- Quests that ask you to salvage an item (break it down for parts) now give the parts they ask for, and the game tells you when your bags are too full. (Reported by players)
- In The Last Resistance your kills count, enemies stay within reach, a Warbot destroyed too early is replaced, and the ship controls can be used. (Reported by players)
- Challenges (optional timed goals) now count the objects you use, show your progress as you play, and show the points you earned. (Reported by players)
- The Salvage button works, the free Protostar's Rucksack every new character gets now opens, and a vendor's Sell Junk button sells your junk. (Reported by players)
- The Smart Shopper title now costs 1 OmniBit and can be bought, so Learning to Shop can be finished. (Reported by players)
- Runes (upgrades you slot into gear): adding a rune slot no longer crashes the game, built-in slots list their runes, and you no longer need an engraving station. (Reported by players)
- Your key settings are saved, health updates as soon as you change gear, level ups show their effect, cancelled spells stop for onlookers, and Gamma Rays hits once per beam. (Reported by players)
- Sign-in details are handled more carefully, password length limits apply everywhere, and bug reports keep fewer private details.

## 2026-11-29: Solitude of Secrets circuits and the Dominion docking bay

### ⬆️ Improvements

- The Windows launcher now downloads from bezgelor.com, so you no longer have to go to GitHub for it.
- The Linux launcher command is now called bezgelor-launcher, and its menu entry Bezgelor. Running the installer again replaces an earlier bezgelor-wildstar install with it.
- In the Exile arkship docking bay, reading the Northern Wilds or Everstar Grove description now shows a short description of that destination in your chat window.
- The account dashboard now starts with how to play: what you need, where to download the launcher, and how to sign in to the game.
- A new account must verify its email address, with the link in the email sent at sign-up, before it can sign in on the website or in the game. The sign-in page can send that email again. Accounts made before this change are not affected.

### 🔧 Fixes

- In the Solitude of Secrets, the Eldan circuits of Servicing Circuitry are no longer drawn as loose pieces you walk through.
- The screens of the Dominion arkship docking bay now show pictures instead of staying blank.
- In Deradune, the lit teleporter to the Combat Training Room for Support Training: Tanking now replaces the pad that stands there instead of being drawn beside it.
- In the Everstar Grove arrival cutscene, your ship no longer lands on top of a ship already standing there.

## 2026-11-28: Character slots on a Signature account

### 🔧 Fixes

- A Signature account now has all 14 character slots at character select, so the offer to unlock more slots no longer appears, also on an account that was given an extra character slot.
- A Signature account can now create its thirteenth and fourteenth characters. An account that has used all its slots is told that the account is full.
- A Dominion character who finishes the hoverboard course now sees Artemis Zin a few steps ahead of the arrival in Warfare Woods, so The Face of the Enemy can be started. Before, she stood too far away to be seen.
- In the Exile combat simulation of the New Player Experience, the Bigger Explosive Sim-Mine can now be detonated. Walking up to it no longer marks its step done and leaves it unusable.
- In the arkship docking bay at the end of the New Player Experience, the wall screens and the Northern Wilds and Everstar Grove destination screens now show their displays instead of staying blank.
- A creature that starts a telegraphed attack now turns to face it and holds that facing until it fires, so the telegraph is drawn where the attack lands, such as the Sim-Turrets' line in the new player combat simulation.
- A creature that dies while its telegraph is filling now clears the telegraph at once.
- In the Dominion combat simulation of the New Player Experience, the Virtual Defense Dagun now stand on the ground. Before, some of them started up to five metres underground and attacked from below until they moved.
- The wall screens of that docking bay now keep their displays instead of going dark after a moment.
- The Sim-Turrets in the Exile lane of the new player combat simulation now draw their line toward the player they fire at, not away from them.
- A creature no longer turns its telegraph back onto a player who stepped out of it as the attack fires; it keeps its aim until the attack is over.

## 2026-11-11: AMPs that change your other abilities

### ✨ New Features

- The Cooldown Reduction AMPs now shorten the cooldown of the abilities you cast, five percent per rank.
- The AMPs that lower Focus costs now take their share off what your abilities cost in Focus, two percent per rank.
- The AMPs that raise the healing you give or receive now change what your heals restore.

### 🔧 Fixes

- In Evil from the Ether, the "don't get hit" bonus is lost when Katja Zarkhov's exploding portals burst on a player once the bridge has begun, not only when a player dies.

## 2026-11-10: Boss fights in Stormtalon's Lair and the Ruins of Kel Voreth

### 🔧 Fixes

- A boss's area attacks no longer hit the creatures on its own side, such as Blade-Wind's Electrostatic Pulse striking his Static Wisps and the Thundercall Sentinels in Stormtalon's Lair.
- Slavemaster Drokk in the Ruins of Kel Voreth now marks a player when he reorients below 40% health, and his chasers go after that player, as the fight intends.

## 2026-11-05: Quest kills and casts count for more creatures

### 🔧 Fixes

- A cast of Migisi's stinkbombs on a Redmoon Marauder now counts toward "Use Migisi's stinkbombs on Redmoon Marauders" in Redmoon's Reekage, so the quest can be finished.
- The same holds for the other spell objective that names its targets by faction, so its casts on those creatures count too.
- A creature that a quest lists among the foes to kill, such as the Holdout and Truthbound cultists of "Purging the Truth(bound)", can be attacked and hit back, even when it is friendly to all factions.

## 2026-11-04: Dungeon runs from the group finder end properly

### 🔧 Fixes

- A group that enters the Ruins of Kel Voreth or Stormtalon's Lair through the group finder is now told when the run is over and can use the Leave button, as in the expeditions.
- The Ruins of Kel Voreth awards its 40-minute bonus when Forgemaster Trogun falls last, so a quick full clear now earns the silver medal instead of bronze.

## 2026-10-31: Abilities follow the augments your character has taken

### 🔧 Fixes

- An ability that an augment grants, such as Tremor for a Warrior, is added to your ability list as soon as you take that augment, and taken off it as soon as you remove the augment, without logging in again.
- The Exile quest "Boss Xagg's Due" in Galeras can now be finished: the Dust Stalker's access panel takes your character into Boss Xagg's ship, and the exit control panel takes it back out.

## 2026-10-27: Chambers below the terrain count for their quest steps

### 🔧 Fixes

- A quest step that sends your character into a chamber beneath the terrain, such as the Augmentation Chamber of "Making Contact", now counts when your character walks in, so the quest can go on.

## 2026-10-26: Chat commands stand out on the website

### ✨ New Features

- The community section of the website has a new Engineering notes page with short, dated results from the project's engineering and testing work.

### ⬆️ Improvements

- On the website, commands you type in the game's chat, such as /c bug or /fk, now show with a chat icon and a dotted underline, so they are not mistaken for web addresses.

### 🔧 Fixes

- The tester commands /c quest prep and /c quest setup with prep now complete only earlier quests your character's race, class and faction could have done, so a Cassian is no longer given a quest only Mechari can take.
- A cone attack, such as a Stalker's Shred, now hits an enemy that stands against your character, as it hits one a step away.
- Clicking the transport portals of the Fragment Zero and Steady Traveler expeditions now takes your character through, so their quests can be completed.
- "Loftite" Pike in Algoroc's Demonclaw Pass now gives Mining Opportunity while the Pikefall Expedition runs: standing beside him no longer makes your character part of the event.

## 2026-10-25: Store offers, a new server name, and the Linux client

### ✨ New Features

- On the testing server the store has a Play to Win section of novelty offers at nominal prices, and testers can give themselves coins with /c store coins.
- The WildStar client runs on Linux through Proton. An installer script sets it up and a doctor command checks the setup. Linux is in testing: it has been tested on Arch Linux with Intel graphics.
- The community section has a Testing status page: what has and has not been tested for release 1.0, the state of each platform, and how to help test.
- The game now tells you why a quest cannot be accepted or handed in, and what is still left to do.

### ⬆️ Improvements

- The Field Kit download page shows the add-on's checksum, and the server limits floods of requests and error reports from the add-on.
- The testing server is now called Arboria in the server list.
- The download page has install steps for Windows, Linux, Steam Deck and Mac, each labelled Supported, In testing or Untested.
- The Steam Deck and Mac guides open with numbered setup steps, followed by troubleshooting and a checklist for test reports.
- A bag can be swapped for one with fewer slots in its bag slot as long as the items in the bags still fit in the remaining slots.

### 🔧 Fixes

- The in-game store lists its offers again, including the Featured Items page: they were sent in one message too big for the game client, so every category showed empty.
- In the Combat Training Room the Holo-Assailant dummies can be hit and taunted by players of both factions, so the Support Training tanking objectives can be finished from either side.
- After the confrontation in The Face of Justice, Pyrius Octavian stays in view of Dominion players, so they can fight him and finish the quest.

## 2026-10-24: Three quests you could not finish

### ⬆️ Improvements

- In By Leaps and Bounds, Shoveljaw Boulderbacks and Crushers drop Pure Loftite Fragments too, as well as the loftite crystals you jump through.
- Field Kit 1.1.12: The News tab shows only the release notes. The fixes you helped with are checked in My reports, under Report a bug.

### 🔧 Fixes

- They're Back! is ready to hand in as soon as you take it, and Finish Him! follows. If you already have it, it finishes with your next quest step.
- In The New Plague, curing the last prisoner completes the quest, and Taking Ehlsa Alive follows.
- In Learning to Shop, taking the Smart Shopper title from your account inventory to your character completes the quest.
- In the Tradeskill Hub's first gathering missions, equipping your new pickaxe, chainsaw or relic blaster now completes the Equip step, even if you equipped it before taking the mission, so the mission can be handed in.
- A quest you took with full bags and never got its quest item for, such as the grenades of Fiery Vengeance or the railgun of Up, Up, and Away, now gives you that item as soon as you make room in your bags or move to another zone.
- Health comes back out of combat again near creatures that cannot reach you: a creature that is stuck and cannot reach you lets go after 10 seconds and goes home. One that is chasing you keeps chasing.
- Field Kit 1.1.12: Report rows show what you wrote in full, wrapped at word breaks, instead of cut into lines of the wrong length.
- Field Kit 1.1.12: News release notes and the report rows no longer fail with a Config.lua error when they draw.

## 2026-10-23: Field Kit connects, release notes on the News tab

### ✨ New Features

- /c news shows the release notes and the fixes you helped with, for everyone.
- On the testing server every player has the tester tools for their own character: quest setup, teleport to a quest, level, revive and killing the creature they target.
- Field Kit 1.1.9: The Field Kit connects to the server in the game.
- Field Kit 1.1.9: Settings has a Welcome window choice: always, only when a daily reward is waiting, or never.

### ⬆️ Improvements

- The realm list and /c help say which server you are on, for example Bezgelor - Testing, and mail about your bug report names the server you reported it on.
- Field Kit 1.1.9: Release notes are cards: the date and title, then what the server changed and what the Field Kit changed, each as a list. A card grows to fit its words.
- Field Kit 1.1.9: The News tab opens first, with the release notes above the fixes you helped with.
- Field Kit 1.1.9: A request shows a loading line while it waits. A long wait for the game's send budget says how long.
- Field Kit 1.1.9: Report rows say what you wrote, the target or category, the date filed, and the report number in the tooltip.

### 🔧 Fixes

- Walk-in portal pads go off when you reach their centre, not when you touch their edge.
- A ban disconnects a banned player from every instance they are on.
- Switching realms stores your session key correctly, and character select checks that you are on the realm you chose.
- A melee flyer comes down to its target, and a swing needs level ground.
- An emote aimed at a unit credits the quest objectives that name that unit.
- Accepting a quest is refused, with a reason, when the items it would give you do not fit in your bags.
- Quest items leave you when you abandon the quest, and starter items drop only for a character who can take that quest.
- In The Face of Justice, Pyrius Octavian turns on you once you confront him, so you can bring him to justice.
- In Blinding Light, leaving the Recombination Chamber completes its step.
- Field Kit 1.1.9: The Welcome window choices are one group, and the one you pick is kept.

## 2026-10-22: Escorts and tours, combat fixes, and the Field Kit

### ✨ New Features

- /c why quest explains a quest step by step, with its units and where they are; /c known lists the known issues.
- Field Kit 1.0.1: The Field Kit, our add-on for testing and bug reports, is on the download page with its guides.
- Field Kit 1.0.1: Why, known issues and fixes to check appear in the add-on and in the quest tracker.
- Field Kit 1.0.1: Right-click a quest on the Quests page for the tracker's menu entries.

### ⬆️ Improvements

- A targeted hit misses when terrain covers the line to its target as the hit lands.
- Field Kit 1.0.1: One status line at the top, every tab explained, and the Tester tab waits until the server answers.

### 🔧 Fixes

- A creature attacks only a player whose game shows it and whom it can see, so nothing strikes you from beyond the view.
- A hit lands when the caster's swing connects.
- Escort and tour objectives work: an escort walks its route, and boarding a quest vehicle counts for the objective its route belongs to.
- Area spells take their target limit from the game data, so Mending Probes heal yourself and up to four allies.
- Friendly To All creatures that no quest asks you to kill stay at peace.
- Heals over time heal friendly creatures, and a square area reaches the units on its corner lines.
- Field Kit 1.0.1: The Field Kit joins its channel to the server even when the game's windows load late, and reports its own errors to the server as bug reports.
- Field Kit 1.0.1: Tooltips appear at the cursor, not over the chat window.

## 2026-10-21: Portals, death, loot and spells

### ⬆️ Improvements

- A dead player lies as a corpse where they fell, and a player who arrives later sees the corpse lying down.
- Loot, credits, experience and quest progress reach you first and are saved behind, so a slow disk no longer delays your loot.

### 🔧 Fixes

- Walk into the training teleporters and other portals the game shows no click for; they take you in.
- A quest vehicle with a route flies it as a taxi flight, and no longer waits at the landing.
- A quest turn-in that your bags cannot hold is refused, and the reward is not mailed to you.
- A missile hits when it arrives, and a ground-targeted spell goes off where you placed it.
- A cast-time spell pressed while you are still moving goes off instead of being cancelled.
- Creatures whose spells deal no damage strike with a weapon attack, so they hit back.
