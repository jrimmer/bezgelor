# Quest loot amounts: how much one kill gives

Some collect steps ask for many pieces of one thing: 60 Spider Legs, 30 Dreg Feet. In retail the pieces fell as
loot, often several from one enemy. No client table says how many, so a kill gives 1 unless a recording shows the
amount. The amounts we know are in `apps/bezgelor_data/priv/data/quest_loot_amounts.json` and used by
`BezgelorWorld.Quest.LootAmounts` (GitHub #2763).

**Recordings wanted.** A video of retail play that shows the quest tracker before and after a kill settles a step.
Open an issue with the link, the time in the video and the quest.

## What the recordings show

The tracker shows a percentage, rounded down. Each reading is the change after one or more kills.

| Quest | Step | Kill | Change | Pieces | Recording |
|---|---|---|---|---|---|
| Deep-Fry Everything (7205) | 60 Spider Legs | 2 Sandwisp Crawlers | 0% to 16% | 10 | [10:09](https://youtu.be/GaL-XsH934c?t=609) |
| | | Sandwisp Creeper | 16% to 26% | 6 | [10:18](https://youtu.be/GaL-XsH934c?t=618) |
| | | Sandwisp Spinner | 26% to 40% | 8 | [11:01](https://youtu.be/GaL-XsH934c?t=661) |
| | | Sandwisp Stalker | 40% to 48% | 5 | [11:23](https://youtu.be/GaL-XsH934c?t=683) |
| | | 2 Sandwisp Crawlers | 48% to 65% | 10 | [11:31](https://youtu.be/GaL-XsH934c?t=691) |
| | | Sandwisp Creeper | 65% to 75% | 6 | [11:40](https://youtu.be/GaL-XsH934c?t=700) |
| | | 3 Sandwisp Crawlers | 75% to done | 15 or more | [11:51](https://youtu.be/GaL-XsH934c?t=711) |
| | | Sandwisp Stalker | 31% to 38% | 4 | [7:07](https://youtu.be/ZfO6-7dilJs?t=427) |
| | 5 mandibles | 2 Shinysand Burrowers | 0% to 80% | 4 | [2:07](https://youtu.be/ZfO6-7dilJs?t=127) |
| Foot for a Foot (7163) | 30 Dreg Feet | 2 Foulflesh Brutes | 13% to 26% | 4 | [59:51](https://youtu.be/GaL-XsH934c?t=3591) |
| | | Foulflesh Barbarian | 26% to 33% | 2 | [60:38](https://youtu.be/GaL-XsH934c?t=3638) |
| | | 3 Foulflesh Brutes | 33% to 53% | 6 | [61:11](https://youtu.be/GaL-XsH934c?t=3671) |
| | | Foulflesh Windshaman and Grappler | 53% to 60% | 2 | [61:31](https://youtu.be/GaL-XsH934c?t=3691) |
| | | 3 Foulflesh Grapplers | 60% to 76% | 5 | [61:46](https://youtu.be/GaL-XsH934c?t=3706) |
| | | Foulflesh Boneclaw | 76% to 80% | 1 | [61:57](https://youtu.be/GaL-XsH934c?t=3717) |
| | | Foulflesh Boneblade | 80% to 86% | 2 | [62:15](https://youtu.be/GaL-XsH934c?t=3735) |
| | | Foulflesh Sandshaman and Grappler | 86% to 96% | 3 | [62:28](https://youtu.be/GaL-XsH934c?t=3748) |

Where one enemy gave different amounts, a kill rolls between them. Where only a group kill was seen, the row holds the
average or the only split that fits, and says so (`"seen": "group"`).

The Sandwisp Venom Spitter's 5 legs are a guess: no recording shows it alone. These creatures of the same steps were
not seen at all and give 1: Shinysand Digger, Shinysand Creeper, Shinysand Tunneler and Foulflesh Thrasher.

The amounts do not follow the rule for kill steps (`BezgelorWorld.Quest.KillCredit`): it would give 1 leg for a
Crawler and 12 for a Spinner. So there is no general rule for the steps below.

## Steps that still need a recording

These 214 quests have 249 collect steps that enemies feed and that ask for more than one piece. Each kill gives 1 today.
Some of them may have dropped one piece a kill in retail too.

| Quest | Id | Level | Steps (pieces) |
|---|---|---|---|
| Blood for Blood | 3170 | 6 | 4156 (2) |
| Garr Wrestler | 3177 | 6 | 4167 (5) |
| Empowered Tower | 3486 | 3 | 4485 (5) |
| An Aurin Infestation | 3509 | 11 | 4533 (3) |
| The War On Slush | 3927 | 10 | 5151 (6) |
| Storm's Breath | 4511 | 19 | 6161 (8) |
| Scientific Recovery | 4515 | 18 | 6155 (8) |
| Carcass Discovery | 4539 | 8 | 6184 (6) |
| Medical Mishap | 4713 | 9 | 6517 (6) |
| Summoning the Ravager | 4731 | 20 | 6531 (4), 6532 (4), 6533 (4) |
| Honey Haulin' | 4747 | 15 | 6574 (8) |
| Crash Reprogramming Course | 4794 | 16 | 6689 (8) |
| Deadly Gas | 4801 | 16 | 6705 (3) |
| Anomalous Augmentation | 4847 | 17 | 6748 (6), 13833 (6) |
| One Last Haircut | 4938 | 21 | 6971 (8) |
| Butchering for the Butcher | 5028 | 23 | 7184 (5), 7185 (5) |
| Brain Dump | 5040 | 23 | 7216 (6) |
| Splorg Sniffles | 5063 | 23 | 7235 (12) |
| Hungry and Desperate | 5120 | 23 | 7356 (8) |
| Krazog's Gutpunch Brew | 5126 | 23 | 7376 (12), 7377 (12) |
| Getting Back to Biking | 5128 | 23 | 7389 (8) |
| Check on Windward Notch | 5136 | 15 | 7393 (5) |
| Dominion Crash Data | 5182 | 14 | 7514 (8) |
| Ammunition Reloaded! | 5187 | 14 | 7521 (15) |
| Delectable Drumsticks | 5307 | 15 | 7769 (6) |
| Set Them Free | 5324 | 21 | 10603 (3) |
| Power of a Frozen Heart | 5358 | 23 | 7885 (3) |
| Intel Never Dies | 5378 | 23 | 15623 (12) |
| Krazog's Gutpunch Brew | 5463 | 23 | 8040 (12), 8041 (12) |
| Scientific Sampling | 5469 | 12 | 8066 (10) |
| The Chompacabra Menace | 5492 | 21 | 8141 (15) |
| Diplomatic Preparations | 5510 | 10 | 8166 (8) |
| Shattered in the Snow | 5540 | 25 | 8205 (10) |
| The Lighting of the Lanterns | 5545 | 25 | 8210 (8), 8316 (8), 8317 (8) |
| Tools, Not Toys! | 5554 | 15 | 8453 (16) |
| Venomous Intent | 5584 | 3 | 8235 (7) |
| Deep Sea Diving | 5586 | 25 | 8237 (20) |
| Blood Moonshine | 5587 | 25 | 8356 (20) |
| The New Plague | 5618 | 15 | 8403 (7) |
| Datachrons of the Departed | 5689 | 25 | 8481 (15) |
| Terminite Tissue Trial | 5698 | 9 | 8496 (10) |
| Datachrons of the Departed | 5702 | 25 | 8499 (15) |
| Search and Seizure | 5713 | 4 | 8602 (6) |
| Venom Sacs | 5751 | 9 | 8599 (10) |
| Minimizing Losses | 5834 | 26 | 8847 (16) |
| Exotic Furs | 5838 | 26 | 8849 (10) |
| On The Rocks | 5839 | 26 | 8850 (12) |
| ZubbleBubble Trouble | 5840 | 26 | 8851 (10) |
| Offerings from the Deep | 5852 | 28 | 8875 (12) |
| Eldan Insecurity | 5857 | 3 | 8784 (6) |
| Seizing Control | 5859 | 4 | 8787 (5) |
| Into the Undertow | 5887 | 27 | 8858 (25) |
| Into the Undertow | 5888 | 27 | 8859 (25) |
| Hostile Acquisitions | 5919 | 13 | 8900 (3) |
| A Shocking Solution | 5924 | 12 | 8932 (5) |
| Original Modifications | 5935 | 28 | 8964 (5) |
| The Key to Power | 5959 | 4 | 9024 (6) |
| Top Tier Taste | 5973 | 15 | 9044 (6) |
| Swallowed Supplies | 5988 | 13 | 9084 (8) |
| Fragmented Memory | 5993 | 13 | 12954 (6) |
| Unscheduled Maintenance | 6008 | 16 | 9134 (20) |
| Order of Battle | 6032 | 17 | 9179 (8) |
| Batteries Found Near Me | 6166 | 34 | 9485 (22) |
| Tear 'em Out by the Roots | 6190 | 35 | 9408 (10) |
| Uncovering the Past | 6234 | 37 | 9624 (12) |
| Pieces of the Puzzle | 6240 | 37 | 9708 (6) |
| Relocation Tactics | 6259 | 50 | 9556 (5) |
| A Plagued Forest | 6303 | 4 | 9684 (5) |
| Crystalline Immunity  | 6327 | 19 | 9687 (12) |
| Trial of Purity | 6341 | 35 | 18107 (12) |
| Prowler Pelts | 6358 | 36 | 9763 (8) |
| Grizzled Giants | 6359 | 36 | 9764 (8) |
| Feathers of Fury | 6360 | 36 | 9765 (10) |
| Raucous Razortail | 6361 | 36 | 9766 (8) |
| Shiny Fever | 6365 | 50 | 9755 (5), 9757 (10) |
| Artifacts of the Sisterhood | 6387 | 36 | 9816 (14) |
| Artifacts of the Sisterhood | 6395 | 36 | 9826 (14) |
| Imprint Identification | 6425 | 19 | 9870 (8) |
| Tender Insides | 6488 | 50 | 10044 (10) |
| Batteries Found Near Me | 6498 | 34 | 10068 (22) |
| Sacred Swordforge | 6542 | 37 | 10143 (8) |
| Torine Lifewater | 6557 | 37 | 10178 (12) |
| Fragments are Better than Nothing | 6579 | 8 | 10386 (5) |
| Mouths To Feed  | 6592 | 7 | 10257 (6) |
| A Bad Snog | 6598 | 9 | 12932 (12) |
| Glitterfur Assistance | 6610 | 6 | 16214 (8) |
| Composing a Toxoid | 6624 | 7 | 10296 (5) |
| Scientific Method | 6650 | 12 | 11567 (8) |
| Moodie Necropsy | 6661 | 8 | 10400 (7) |
| Moodoo Voodoo | 6667 | 8 | 10482 (16), 10484 (3) |
| Flower Brigade | 6679 | 6 | 10497 (8) |
| Extinguishing the Embers | 6710 | 21 | 14731 (5) |
| Exanite Examination | 6733 | 20 | 10434 (35) |
| Kill Them All... for Science | 6888 | 9 | 12585 (25) |
| Security Protocol | 6914 | 10 | 12739 (7) |
| Unnatural Selection | 6918 | 10 | 13073 (10) |
| What's Yours Is Mine | 6930 | 50 | 12636 (20) |
| Primal Blades | 6952 | 12 | 12605 (6) |
| Alchemy Hunt | 6954 | 12 | 12631 (8), 12632 (6), 12633 (2) |
| Further Analysis | 6957 | 12 | 12727 (6), 12733 (3) |
| Sapwork | 6966 | 12 | 15911 (4) |
| Godwood Ascension | 6979 | 12 | 12678 (8) |
| Research and Development | 6990 | 11 | 12800 (5) |
| ANALYSIS: Footlocker Fishing | 7038 | 50 | 12867 (5) |
| Frozen Dinners | 7068 | 50 | 12995 (25) |
| Frozen Dinners | 7069 | 50 | 12997 (25) |
| A New God | 7072 | 50 | 13004 (3) |
| A New God | 7074 | 50 | 13026 (3) |
| Shaleback Hooves | 7186 | 41 | 13173 (32) |
| Can't Make an Omelet Without Eggs | 7190 | 41 | 13181 (12) |
| A Real Fixer-Upper | 7331 | 25 | 13400 (10) |
| A Real Fixer-Upper | 7332 | 25 | 13404 (10) |
| Scent of the Warhound | 7349 | 20 | 13458 (5) |
| Scrolls of Flamedancer Lore | 7380 | 45 | 13678 (12) |
| Augmetic Evidence | 7383 | 45 | 13744 (36) |
| Tiptoe Through the Tulips | 7388 | 45 | 13607 (30) |
| The Eyes Have It! | 7396 | 44 | 13595 (38) |
| Recovering Stolen Property | 7401 | 45 | 13543 (25) |
| Small Parts Hazard | 7430 | 44 | 13704 (54) |
| Seismic Disruption | 7431 | 44 | 13725 (12) |
| An Outside Influence | 7437 | 50 | 13524 (20) |
| Missing Technologies | 7498 | 50 | 13584 (12) |
| The Arboretum | 7499 | 3 | 13660 (8) |
| Boulders to Pebbles | 7572 | 50 | 13787 (22) |
| Boulders to Pebbles | 7573 | 50 | 13788 (22) |
| Just Another Brick | 7666 | 46 | 14108 (20) |
| Power Denied | 7728 | 29 | 14080 (10), 14088 (10), 14090 (10) |
| Cut Off the Source | 7729 | 29 | 14081 (10), 14091 (10), 14092 (10) |
| The Skeech Code | 7730 | 29 | 14109 (20) |
| In Their Blood | 7731 | 29 | 14110 (20) |
| Native Foodstuffs | 7742 | 30 | 14217 (20), 14250 (20) |
| Foods of the Desert | 7743 | 30 | 14218 (20), 14251 (20) |
| Tainted Samples | 7751 | 39 | 14273 (12) |
| Enhancement Offline | 7765 | 40 | 14361 (12) |
| Clamoring for Crimson Ore | 7769 | 40 | 14292 (10) |
| Cultivating the Costs | 7801 | 44 | 14312 (30) |
| No Bones About It | 7847 | 45 | 14385 (10) |
| Highway Robbery | 7850 | 45 | 14300 (12) |
| Alchemical Potential | 7854 | 29 | 14194 (32) |
| Destructive Potential | 7855 | 29 | 14380 (32) |
| A New Friend | 7862 | 29 | 14258 (8) |
| A Hungry Cub | 7863 | 29 | 14461 (8) |
| Elemental Core Collection | 7870 | 31 | 14277 (16) |
| Gathering the Cores | 7871 | 31 | 14487 (16) |
| Techno-Phobia | 7897 | 47 | 14165 (15) |
| Indigestion | 7966 | 47 | 14384 (15) |
| Techno-Phobia | 8041 | 47 | 14539 (15) |
| Indigestion | 8046 | 47 | 14547 (15) |
| Just Another Brick | 8056 | 46 | 14575 (20) |
| Tainted Samples | 8073 | 39 | 14585 (12) |
| Minutes to Madness | 8158 | 49 | 15350 (4) |
| Capsules of Corruption | 8160 | 49 | 15232 (20) |
| Cores of War | 8167 | 34 | 14977 (20) |
| Meat and Fruit | 8211 | 28 | 14967 (7) |
| Sought After | 8270 | 29 | 15188 (15) |
| Augmetic Evidence | 8550 | 45 | 15225 (45) |
| Pick Up the Pieces | 8573 | 48 | 15268 (5) |
| Sought After | 8593 | 29 | 15336 (15) |
| The Arboretum | 8804 | 3 | 15807 (8) |
| Sacred Idols [DAILY] | 8926 | 38 | 16049 (10) |
| Secrets of the Pell | 8927 | 50 | 16073 (20) |
| Rite of Elements | 8933 | 50 | 16050 (4), 16051 (4), 16052 (4), 16053 (4) |
| Pick Up the Pieces | 8983 | 48 | 16171 (5) |
| Components for Life | 8994 | 50 | 16322 (12) |
| Active Ingredients | 8995 | 50 | 16262 (20) |
| Perfect Blemishes | 9002 | 50 | 16512 (12) |
| Maximum Potency | 9004 | 50 | 16519 (20) |
| Braving the Elements [GROUP 5+] | 9016 | 50 | 16269 (50), 16271 (50), 16272 (50), 16273 (50), 16274 (50), 16275 (50) |
| Starting from Scratch | 9054 | 50 | 16302 (10) |
| Mob Mentality | 9057 | 50 | 16309 (6), 16319 (4) |
| Today's Mystery Ingredient | 9095 | 50 | 16442 (8) |
| Sacred Idols | 9107 | 38 | 16450 (10) |
| Mob Mentality | 9120 | 50 | 16472 (6), 16473 (4) |
| Collaborative Research | 9178 | 50 | 16618 (10) |
| Collaborative Research | 9184 | 50 | 17862 (10) |
| Waste Not, Want Not | 9281 | 1 | 17750 (36) |
| Tails of Interest | 9285 | 1 | 17758 (14) |
| An Appetite for Knowledge | 9287 | 50 | 17761 (15) |
| The Core of the Matter | 9297 | 1 | 17779 (8) |
| Milk Steak | 9300 | 1 | 17783 (22) |
| Multi-Core Mods | 9302 | 7 | 17785 (10) |
| Plumage Pillaging | 9303 | 7 | 17786 (6) |
| Baron of the North | 9351 | 1 | 17838 (3) |
| Aqua Hysteria | 9374 | 50 | 17881 (10) |
| The Hottest Fashions | 9427 | 10 | 17985 (5), 17986 (15) |
| Scrappin' and Survivin' | 9543 | 1 | 18254 (12) |
| Shiny Fever | 9664 | 50 | 18538 (5), 18539 (10) |
| Masterful Planning | 9665 | 50 | 18552 (10) |
| Masterful Planning | 9666 | 50 | 18682 (10) |
| Alloy Treatment | 9669 | 50 | 18556 (16) |
| Alloy Treatment | 9670 | 50 | 18641 (16) |
| Slimy Insides | 9677 | 50 | 18542 (10) |
| Stringy Insides | 9678 | 50 | 18543 (10) |
| Jiggly Insides | 9679 | 50 | 18544 (10) |
| An Appetite for Knowledge | 9840 | 50 | 18823 (15) |
| Those Samples Are Sanguine | 9895 | 50 | 18891 (50) |
| Cold as Primal Ice | 9911 | 50 | 18925 (50) |
| Residual Profits | 9913 | 50 | 18927 (50) |
| Fragmentation | 9914 | 50 | 18930 (50) |
| One Foot in the Malgrave | 9939 | 50 | 18970 (50) |
| Process of Elimination  | 9951 | 50 | 18987 (50) |
| [DAILY] Big Wings, Big Feet | 10046 | 50 | 19145 (10) |
| [DAILY] Big Wings, Big Feet | 10047 | 50 | 19146 (10) |
| [DAILY] Savory Shore | 10052 | 50 | 19151 (10) |
| [DAILY] Savory Shore | 10053 | 50 | 19152 (10) |
| The Flow of Power | 10412 | 50 | 21273 (5), 21274 (5), 21275 (5) |
| The Flow of Power | 10423 | 50 | 21276 (5), 21277 (5), 21278 (5) |
| The Iceblood Barrow | 10435 | 50 | 21175 (4) |
| The Iceblood Barrow | 10442 | 50 | 21176 (4) |
| [DAILY] What a Frosty Web We Weave | 10452 | 50 | 21141 (10) |
| [DAILY] What a Frosty Web We Weave | 10453 | 50 | 21142 (10) |
| Galactic Grog | 10514 | 50 | 21282 (50) |
| Redmoon Recon | 10566 | 25 | 21419 (20) |
| Redmoon Recon | 10591 | 25 | 21448 (20) |
