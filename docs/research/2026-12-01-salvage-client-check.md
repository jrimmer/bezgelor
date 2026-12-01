# Why the client lights (or doesn't light) the Salvage button

Production reports 129 and 149 and the owner's round 2 retest (C3): the quest item 32895 and the loot
rucksacks light the Salvage button when dragged, an ordinary breastplate (1219) does not, after a relog too.
Nothing reaches the server when the button stays dark (no `[Salvage]` log line).

## What decides it (established from the client, WildStar64.exe 1.7.8.16042)

`InventoryBag.lua` (`OnSystemBeginDragDrop`) calls `item:CanSalvage()`: the Lua method is the client function
at `0x140419c20` (found through the method table at `0x140c58c70`), which runs the check at `0x1403d67d0` on the
item's static row and the local player. The check returns 0 for "can salvage". Its rules, read from the
disassembly and re-run under Unicorn on a synthetic row (`tools/research/salvage_client_check.py --emulate`):

| Refusal | When |
|---|---|
| 0x06 | no row for the item |
| 0x48 | Item2 flags bit `0x100` is set |
| 0x48 | no Salvage row of the item's type with level <= the item's power level, and no exception row |
| 0x2a | the local player's level (`[[client+0x78]+0x38]`, the entity's Level stat) is below GameFormula 1034 `dataint0` (8), unless an exception row has flag bit 0 |
| 0x2a | exception flag bit 1 and the player's level is below the item's required level |
| 0x20 | exception flag bit 2 and the player state `0x707` is not 74335 / 74313 |

The bag is checked again by `HelperSetSalvageEnable` (the Salvage All button: any item with `CanSalvage` and
not `CanAutoSalvage`).

## What follows for item 1219

1219 (type 15, quality 4, power level 21, flags 16384) passes every condition in our data: no `0x100`, Salvage
rows of type 15 start at level 5, no exception row is needed. The quest item 32895 has an exception row with
flags 0, so it only lights when the player's level is at least 8: it lit for the owner's level 15 character, so
the level value is fine. The `0x4000` flag has one extra step in the row builder (it needs item 74201 to exist
in the client's own Item2 table; it does).

So the dark button for 1219 is **not explained by anything the server sends or by our tables**. The static
verdict of every item can be listed with `python3 -I tools/research/salvage_client_check.py <ids>`.

## What would settle it

The effective power level at row+0x0c is computed by the client's row builder (`0x140444b..` ->
`0x14040c310` -> `0x14040d060`) and was not emulated. If it came out below 5 for 1219 the Salvage lookup
would refuse it (0x48). Retest items to separate cases (all level 15 Lytie, after the owner drags them):

* 1138 and 447: type 15, quality 4, flags 0 (same type as 1219, without the `0x4000` flag)
* 1463 (type 1) and 8896 (type 8): flags 0
* 14111 (type 15, flags `0x4000`) and 5465 (type 51, flags `0x4000`)
* 84804 (flags 257 = `0x101`): must stay dark (bit `0x100`); the server's own `Salvage.salvageable?` ignores
  that bit (decor 15354, flags 257, is "salvageable" there), a small server leniency.

If 1138/447 light and 1219/14111 do not, the `0x4000` flag path matters; if none of the ordinary items light,
the row builder's computed level is the suspect and the next step is emulating it.
