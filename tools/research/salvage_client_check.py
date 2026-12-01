#!/usr/bin/env python3
"""Would the WildStar client light its Salvage button for an item? (production reports 129, 149; round 2 C3)

The inventory addon asks `item:CanSalvage()` when a drag starts and enables the Salvage button only on a
true answer; nothing reaches the server otherwise. The Lua method is the client function 0x140419c20
(WildStar64.exe 1.7.8.16042), which calls the check at 0x1403d67d0 with the item's static row. From the
disassembly (all offsets are the client's in-memory Item2 row, not the .tbl record):

  row+0x14c  Item2 flags (record +0x7c)       bit 0x100 set      -> refused (0x48)
  row+0x144  Item2 type id                    Salvage rows of this type (client map keyed by type)
  row+0x0c   effective power level            the best Salvage row with level <= this must exist,
                                              else refused (0x48); it is the Item2 powerLevel unless
                                              the fixed-level flag (flags bit 0x100000) is set
  SalvageException row for the item id        found: replaces the table row; exception flags
                                              bit 0 lets it through below the level in GameFormula 1034,
                                              bit 1 needs player level >= the item's required level (row+0x15c),
                                              bit 2 needs the player state 0x707 in 74335 / 74313 (0x20)
  [[client+0x78]+0x38]  the local player's level (the entity's Level stat), GameFormula 1034 dataint0 = 8:
                        below it an item with no exception row, or one without flag bit 0, is refused (0x2a)

The client's answer is "can salvage" when the check returns 0. This tool applies those rules to our data
(`python3 -I tools/research/salvage_client_check.py 1219 14111`), and with `--emulate` runs the client's own
check under Unicorn on a synthetic row/player (needs WILDSTAR_CLIENT_EXE, unicorn, pefile) to show the reading
holds. Never distribute the client binary or its output beyond what you need.
"""
import argparse
import json
import os
import struct
import sys

DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'apps', 'bezgelor_data', 'priv', 'data')
FLAG_NO_SALVAGE = 0x100
FLAG_FIXED_LEVEL = 0x100000
MIN_LEVEL = 8  # GameFormula 1034, dataint0


def _table(name, key):
    with open(os.path.join(DATA, name), encoding='utf-8') as f:
        d = json.load(f)
    return d[key]


def load():
    items = {r['id']: r for r in _table('items.json', 'items')}
    by_type = {}
    for r in _table('Salvage.json', 'salvage'):
        by_type.setdefault(r['item2TypeId'], []).append(r['level'])
    exceptions = {r['item2Id']: r['flags'] for r in _table('SalvageException.json', 'salvageexception')}
    return items, by_type, exceptions


def verdict(item_id, items, by_type, exceptions, player_level=15):
    """(lights, reason) as the client's check at 0x1403d67d0 decides it for the static row."""
    row = items.get(item_id)
    if row is None:
        return False, 'no such item (0x06)'
    flags = row['flags']
    if flags & FLAG_NO_SALVAGE:
        return False, 'Item2 flags bit 0x100 (0x48)'
    ex = exceptions.get(item_id)
    levels = by_type.get(row['type_id'], [])
    table_ok = any(lv <= row['power_level'] for lv in levels)
    if not table_ok and ex is None:
        return False, 'no Salvage row of type %d at power level %d, no exception (0x48)' % (row['type_id'], row['power_level'])
    if player_level < MIN_LEVEL and (ex is None or not ex & 1):
        return False, 'player level %d below %d (0x2a)' % (player_level, MIN_LEVEL)
    if ex is not None and ex & 2 and player_level < max(row['required_level'], 1):
        return False, 'exception bit 1: player level below the item level (0x2a)'
    if ex is not None and ex & 4:
        return None, 'exception bit 2: needs player state 0x707 in 74335/74313 (not decidable here)'
    return True, 'exception row (flags %d)' % ex if ex is not None else 'Salvage row of type %d level <= %d' % (row['type_id'], row['power_level'])


def emulate(row_type, row_flags, power, req_level, salvage_levels, player_level):
    """Run the client's check 0x1403d67d0 on a synthetic row, Salvage map and player. Returns its result code."""
    import pefile
    from unicorn import Uc, UcError, UC_ARCH_X86, UC_MODE_64
    from unicorn.x86_const import UC_X86_REG_RAX, UC_X86_REG_RCX, UC_X86_REG_RDX, UC_X86_REG_R8, UC_X86_REG_RSP
    exe = os.environ['WILDSTAR_CLIENT_EXE']
    pe = pefile.PE(exe)
    base = pe.OPTIONAL_HEADER.ImageBase
    img = pe.get_memory_mapped_image()
    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    uc.mem_map(base, (len(img) + 0xFFF) & ~0xFFF)
    uc.mem_write(base, img)
    s0, stack, ret = 0x50000000, 0x10000000, 0x40000000
    uc.mem_map(s0, 0x200000)
    uc.mem_map(stack, 0x200000)
    uc.mem_map(ret, 0x1000)
    uc.mem_write(ret, b'\xcc')
    # the client's cached copy of GameFormula 1034 (computed flag 0x140c8a724, value 0x140c8a720) and its init guard
    uc.mem_write(0x140c8a718, struct.pack('<I', 3))
    uc.mem_write(0x140c8a724, struct.pack('<I', 1))
    uc.mem_write(0x140c8a720, struct.pack('<I', MIN_LEVEL))
    row, game, player, mgr, h1, h2, node, val, vec = (s0 + o for o in (0x1000, 0x2000, 0x3000, 0x4000, 0x5000, 0x6000, 0x7000, 0x8000, 0x9000))
    uc.mem_write(row + 0xc, struct.pack('<I', power))
    uc.mem_write(row + 0x144, struct.pack('<I', row_type))
    uc.mem_write(row + 0x14c, struct.pack('<I', row_flags))
    uc.mem_write(row + 0x15c, struct.pack('<I', req_level))
    uc.mem_write(game + 0x78, struct.pack('<Q', player))
    uc.mem_write(player + 0x38, struct.pack('<I', player_level))
    uc.mem_write(0x140c659b8, struct.pack('<Q', mgr))
    uc.mem_write(mgr + 0x10, struct.pack('<Q', h1))
    uc.mem_write(mgr + 0x30, struct.pack('<Q', h2))
    uc.mem_write(h1 + 8, struct.pack('<Q', node))
    uc.mem_write(node + 0x20, struct.pack('<I', row_type))
    uc.mem_write(node + 0x28, struct.pack('<Q', val))
    ptrs = []
    for k, lv in enumerate(salvage_levels):
        r = s0 + 0xA000 + k * 0x20
        uc.mem_write(r, struct.pack('<III', 100 + k, row_type, lv))
        ptrs.append(r)
    uc.mem_write(vec, b''.join(struct.pack('<Q', p) for p in ptrs))
    uc.mem_write(val + 8, struct.pack('<Q', vec))
    uc.mem_write(val + 0x10, struct.pack('<Q', vec + 8 * len(ptrs)))
    sp = stack + 0x100000
    uc.mem_write(sp, struct.pack('<Q', ret))
    uc.reg_write(UC_X86_REG_RSP, sp)
    uc.reg_write(UC_X86_REG_RCX, game)
    uc.reg_write(UC_X86_REG_RDX, row)
    uc.reg_write(UC_X86_REG_R8, 0)
    try:
        uc.emu_start(0x1403d67d0, ret, count=20000)
    except UcError as e:
        return 'emulation error: %s' % e
    return uc.reg_read(UC_X86_REG_RAX) & 0xFFFFFFFF


def main(argv):
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('items', nargs='*', type=int)
    ap.add_argument('--player-level', type=int, default=15)
    ap.add_argument('--emulate', action='store_true', help="run the client's own check on a synthetic row (needs WILDSTAR_CLIENT_EXE)")
    args = ap.parse_args(argv)
    items, by_type, exceptions = load()
    for i in args.items:
        lights, why = verdict(i, items, by_type, exceptions, args.player_level)
        print('%d: %s: %s' % (i, {True: 'lights', False: 'refused', None: 'undecided'}[lights], why))
        if args.emulate and i in items:
            r = items[i]
            code = emulate(r['type_id'], r['flags'], r['power_level'], max(r['required_level'], 1), sorted(by_type.get(r['type_id'], [])), args.player_level)
            print('   client check returns', hex(code) if isinstance(code, int) else code, '(0 = can salvage)')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
