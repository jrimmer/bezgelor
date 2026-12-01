# The rune crash: the client clears an armour piece's rune slots unless its circuit data counts as present

Beads bez-x8q7 (client crash on "add rune slot"), bez-78a2 (empty rune picker). Client: WildStar64.exe
1.7.8.16042 (addresses are RVAs; add 0x140000000 for the loaded address). Found 2026-11-30 by running
the client's own code under the emulator on the exact bytes our server sends
(`tools/research/rune_glyph_block.py`).

## What the client does (established, each by address)

1. **The Item object keeps a circuit object.** `ServerItemAdd` (0x0111) is handled at 0x3b8380, which
   builds the item (0x3b77d0 → constructor 0x569a60 → initialiser 0x569c90). The initialiser copies the
   message's `RandomCircuitData` (struct +0x28) to Item +0xb0 and `RandomGlyphData` (+0x30) to Item +0xdc,
   and at 0x56a6f6-0x56a762 builds a 12-byte circuit object at Item +0x58: seven bytes, then a dword
   **count** at +8.
   * `RandomCircuitData` ≠ 0: the count is its top byte (bits 56-63).
   * `RandomCircuitData` = 0: the count is 1, **except for armour and weapons** (Item2 family, the dword at
     Item2 row +0x140, equal to 1 or 2), where it is 0. The same rule is at 0x40bd50 (the stat builder's
     default circuit) and at 0x3b5400 (repair cost applies only to families 1 and 2).
2. **A count below 1 wipes the item's rune slots.** The item's data object (`ItemData`) holds the decoded
   slot types in a 16-byte block at +0x2e8 (eight 3-bit slot types, then bits 3-5, bits 0-2 and bit 6 of
   `RandomGlyphData`) and a valid flag at +0x4a4 (6 = set). Every merge into it (0x412900, and the
   handlers at 0x4112e0 and 0x41207c) ends with: *if the Item's circuit object exists and its count is
   below 1, zero the block and set the flag to 0*.
3. **A zero flag crashes the add-slot builder.** `BuildRerollOptions` (0x5a20d0, called from
   `GetEngravingInfo` 0x59d130) reads `[ItemData+0x4a4]`; at 0 it uses a NULL pointer and executes
   `movzx eax, byte ptr [rax+9]` at 0x5a2350: access violation reading 0x9. This is the crash file from the
   Windows client (four of them, all at `WildStar64+0x5a2350`), reached when the item has room for another
   slot, i.e. on the click of the second slot. The first slot's picker lists nothing because the cleared
   block has no slot types.
4. **The stat builder agrees** (0x40c635-0x40c6c9): with a circuit count below 1 it replaces the glyph
   structure by an empty one, so the client ignores an armour piece's rune data wherever it reads it.

## What we sent

Every rune-carrying armour and weapon went out with `RandomCircuitData` 0 (28,514 family 1 and 6,955
family 2 items can carry runes; family 26 items, 2,894, are not affected: their count is 1). So for all of
them the client wiped the slot types on arrival: empty picker, and a crash on "add slot". Log out and in
changes nothing, since the login list uses the same item fields. This also explains the owner's control
results on vm1 (item 84804 and the Life rune 78250: nothing offered; slot 2 and reroll crash).

## Emulator results (`tools/research/rune_glyph_block.py`, item bytes as `ServerItemAdd.from_db` writes them)

| Item | family | RandomCircuitData | circuit count | flag after merge | add-slot read |
|---|---|---|---|---|---|
| 84804 Rune Rundown shoulders (fixed Life) | 1 | 0 | 0 | 0, block zeroed | faults (address 9) |
| 66464 (random slots, q4) | 1 | 0 | 0 | 0, block zeroed | faults |
| 80565 (random slots, q4) | 2 | 0 | 0 | 0, block zeroed | faults |
| 25561 (random slots) | 26 | 0 | 1 | 6, block kept | ok |
| the same four with top byte 1 (`--circuit 0000000000000001`) | | 0x0100000000000000 | 1 | 6, block kept (`06 00…` for 84804) | ok |

## The change

`NetworkItem.from_db/1` sets bit 56 of `RandomCircuitData` on every armour or weapon (family 1 or 2) that
carries rune slot data (`mark_circuit_present/1`). The seven circuit property bytes are untouched: a plain
item still has none, a crafted item keeps its properties. Items of other families are unchanged.

## Not established (to check on vm1)

* What byte 7 means in the original game. The client treats it as "the circuit is present" (it is also the
  count the stat builder promotes a non-zero circuit to). Armour that carries rune data should have it set;
  the clear is deliberate, not a bug of ours alone, but we have no retail capture to compare.
* Stats. With the count at 1 the stat builder (0x40c310) takes the circuit as present with all-zero
  properties instead of absent. Its other effects (threshold data, item stats) were read, not run. Compare
  an item's tooltip stats and the character's stats before and after the deploy.
* Whether installing a rune changes the item's stats as expected (the builder now honours the glyph data).

## vm1 retest (after a redeploy of this change)

1. `/c item add 84804`, equip it; open the Runecrafting window by right-click: slot 1 lists Life runes
   (`/c item add 78250` first). Install one.
2. The second slot / "add slot": no crash; the window offers one more slot (client limit 2 for quality 3).
3. An ordinary item: `/c item add 66464` (armour, random slots, quality 4): slot types show, add slot works.
4. Tooltips and character stats of armour with and without rune data look as before.

## Follow-up: a bought slot is counted in RandomGlyphData bits 3-5

After the circuit marker, vm1 showed slot 1 working but a bought second slot (stored slots `[6,4]`,
installed `[78250,0]`) still drawn as "needs to be purchased", and the add button refused.

The window (`Runecrafting.lua` `BuildRunes`) draws one entry per element of `item:GetRuneSlots().arRuneSlots`
and an add button for the rest up to `nMaximum`. The native `GetRuneSlots` (0x41b8d0 → 0x673b80) loops
`for i < slotCount` where `slotCount` is **computed by the client**, not read from the message: the
slot types come from the glyph block (RandomGlyphData bits 7+), the installed runes from the Glyphs array,
and the count from 0x40cf90-0x40d034:

    A = rune instance definedSocketCount, else quality defaultRunes   (+1 for item flag bit 12)
    B = rune instance socketCountMax if non-zero, else quality maxRunes (+1 flag), at most 8;  A = min(A, B)
    slotCount = min( min(A + bits 3-5, B) + bits 0-2, B )

So the slots a player bought exist in the message only as the 3-bit number in **bits 3-5** of
RandomGlyphData; bits 0-2 are extra slots that do not count toward the limit. We sent 0 in both, so
`[6,4]` was read as one slot with a second type that nobody drew. The emulator
(`tools/research/rune_glyph_block.py`, items with `base` and `limit`) gives, for 84804 (A 1, B 2):

| RandomGlyphData | client slot count |
|---|---|
| 768 (6 << 7), as before | 1 |
| 4872 = 6 << 7, 4 << 10, 1 << 3 (after add slot) | 2 (1 with bits 3-5 cleared, the old message) |

The same holds for random-slot gear (66464: base 2, one bought slot: 3 instead of 2).

Change: `NetworkItem.rune_fields/1` writes `max(0, slots - Runes.base_slots(item))` (at most 7) into bits 3-5;
`Runes.base_slots/1` is the client's A above. A and B as read from 0x40efb0 are inputs from data
(rune instance and quality tables), not run on the real tables; the count arithmetic itself is run.
Slot 2 of an already-bought item appears after the next item message (relog or the add-slot reply).
