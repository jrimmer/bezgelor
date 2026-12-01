#!/usr/bin/env python3
"""Does the client keep the rune slot data of an item message? (bez-x8q7, bez-78a2)

Runs three pieces of the WildStar client (1.7.8.16042) under the Unicorn emulator, on the
exact bytes our server sends for an item (`ServerItemAdd`, 0x0111):

  1. the client's own unpack (the oracle), to get the message struct the client builds;
  2. the glyph decode of the item-message handler (0x4115..) and the item's circuit-data
     initialiser (0x56a6f6-0x56a762), then the merge function 0x412900, which clears the
     item's glyph block (the eight rune slot types) and its valid flag when the item's
     circuit data has a count below 1;
  3. the add-slot info builder's read at 0x5a2334-0x5a2354, which dereferences the glyph
     block through the flag and faults at address 9 when the flag is 0.

Input: a JSON list of {"label", "family", "payload_hex"}: the ServerItemAdd payload of an item as
`BezgelorProtocol.ClientOracle.encode(ServerItemAdd, ServerItemAdd.from_db(row))` writes it, and the
item's Item2 family (see docs/research/2026-11-30-rune-crash-circuit-count.md). Optional
`--circuit HEX` overwrites the 8 bytes of RandomCircuitData in the unpacked struct (to try a change
without a server build).

    python3 -I tools/research/rune_glyph_block.py items.json [--circuit 0100000000000001]

A fourth piece, when the item has "base" and "limit": the client's slot count (0x40cffa-0x40d034),
`min(min(base + bits 3-5, limit) + bits 0-2, limit)`, evaluated on the glyph struct the client decodes
from RandomGlyphData, with the field as sent and with bits 3-5 cleared (how the server sent bought
slots before bez-x8q7's slot fix).

Needs the oracle directory of docs/testing/client-oracle.md (WILDSTAR_ORACLE_DIR, WILDSTAR_CLIENT_EXE).
Never distribute the client binary or what this prints beyond what you need.
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', 'community', 'oracle'))
import oracle  # noqa: E402
from unicorn import Uc, UcError, UC_ARCH_X86, UC_MODE_64  # noqa: E402
from unicorn.x86_const import (UC_X86_REG_RAX, UC_X86_REG_RBP, UC_X86_REG_RCX, UC_X86_REG_RDI,  # noqa: E402
                               UC_X86_REG_RDX, UC_X86_REG_RSP, UC_X86_REG_RBX, UC_X86_REG_R8, UC_X86_REG_R9,
                               UC_X86_REG_R13, UC_X86_REG_R14, UC_X86_REG_R15, UC_X86_REG_RSI)

B = 0x140000000
STACK, SCRATCH, RET = 0x10000000, 0x50000000, 0x40000000
ROW = SCRATCH + 0x1000        # fake Item2 row (family at +0x140)
ITEM = SCRATCH + 0x2000       # fake Item game object (circuit pointer at +0x58)
CIRC = SCRATCH + 0x3000       # 12-byte circuit object: bytes 0-6, dword count at +8
DATA = SCRATCH + 0x10000      # fake ItemData (flag at +0x4a4, glyph block at +0x2e8, Item* at +0)
MSG = SCRATCH + 0x20000       # the message's item struct (handler's rdi)
BLOCK = SCRATCH + 0x21000     # decoded glyph block
HOLDER = SCRATCH + 0x22000    # pointer to ItemData (crash site's r15)
SLOTS = SCRATCH + 0x23000     # slot info (count at +0x130)


def emu(client):
    uc = Uc(UC_ARCH_X86, UC_MODE_64)
    uc.mem_map(B, (len(client.image) + 0xFFF) & ~0xFFF)
    uc.mem_write(B, client.image)
    for r, n in ((STACK, 0x200000), (SCRATCH, 0x100000), (RET, 0x1000)):
        uc.mem_map(r, n)
    uc.mem_write(RET, b'\xcc')
    return uc


def run(uc, start, stop, regs):
    sp = STACK + 0x100000
    uc.mem_write(sp, struct.pack('<Q', RET))
    uc.reg_write(UC_X86_REG_RSP, sp)
    for k, v in regs.items():
        uc.reg_write(k, v)
    try:
        uc.emu_start(B + start, B + stop if stop else RET, count=100000)
        return None
    except UcError as e:
        return str(e)


def slot_count(client, glyph, base, limit):
    uc = emu(client)
    GL = SCRATCH + 0x4000
    R = SCRATCH + 0x5000
    uc.mem_write(ITEM + 0xdc, struct.pack('<I', glyph))
    uc.mem_write(ITEM + 0x60, struct.pack('<Q', GL))
    run(uc, 0x56a631, 0x56a6ba, {UC_X86_REG_RDI: ITEM, UC_X86_REG_R14: 0, UC_X86_REG_R15: 1})
    uc.mem_write(R + 0xa0, struct.pack('<Q', GL))
    uc.mem_write(R + 0xd0, struct.pack('<II', limit, limit))
    uc.mem_write(R + 0x100, struct.pack('<I', base))
    run(uc, 0x40cffa, 0x40d034, {UC_X86_REG_RBX: R, UC_X86_REG_RDI: R + 0x100, UC_X86_REG_RSI: R + 0xd4})
    return struct.unpack('<I', uc.mem_read(R + 0x100, 4))[0]


def analyse(client, table, label, payload_hex, circuit_override, family):
    r = client.unpack(table[0x111], bytes.fromhex(payload_hex))
    msg = bytearray(bytes.fromhex(r['struct']))
    if circuit_override is not None:
        msg[0x28:0x30] = circuit_override
    circuit = struct.unpack_from('<Q', msg, 0x28)[0]   # the Item init copies msg+0x28 -> Item+0xb0
    glyph = struct.unpack_from('<I', msg, 0x30)[0]     # msg+0x30 -> Item+0xdc
    item_id = struct.unpack_from('<I', msg, 0x10)[0] & 0x3FFFF
    out = {'label': label, 'item2': item_id, 'RandomCircuitData': hex(circuit),
           'RandomGlyphData': glyph, 'Item2 family (row+0x140)': family}

    uc = emu(client)
    GL = SCRATCH + 0x4000
    uc.mem_write(ROW + 0x140, struct.pack('<I', family))
    uc.mem_write(ITEM + 0xb0, struct.pack('<Q', circuit))
    uc.mem_write(ITEM + 0xdc, struct.pack('<I', glyph))
    uc.mem_write(ITEM + 0x40, struct.pack('<Q', ROW))
    uc.mem_write(ITEM + 0x58, struct.pack('<Q', CIRC))
    uc.mem_write(ITEM + 0x60, struct.pack('<Q', GL))
    uc.mem_write(GL, b'\xff' * 16)
    uc.mem_write(CIRC, b'\xff' * 12)
    # the Item initialiser: glyph decode (0x56a631-0x56a6ba), then circuit object (0x56a6f6-0x56a762)
    e1 = run(uc, 0x56a631, 0x56a6ba, {UC_X86_REG_RDI: ITEM, UC_X86_REG_R14: 0, UC_X86_REG_R15: 1})
    block = bytes(uc.mem_read(GL, 16))
    e2 = run(uc, 0x56a6f6, 0x56a762, {UC_X86_REG_RDI: ITEM, UC_X86_REG_R14: 0})
    count = struct.unpack('<I', uc.mem_read(CIRC + 8, 4))[0]
    out['glyph block the client decodes'] = block.hex()
    out['circuit count (Item+0x58 -> +8)'] = count
    out['init emu errors'] = [e1, e2]

    # the merge of the item data into its ItemData (0x412900): clears the block when count < 1
    uc.mem_write(DATA + 0x4a4, struct.pack('<I', 0))
    uc.mem_write(DATA, struct.pack('<Q', ITEM))
    uc.mem_write(BLOCK, block)
    err = run(uc, 0x412900, None, {UC_X86_REG_RCX: DATA, UC_X86_REG_RDX: BLOCK,
                                   UC_X86_REG_R9: 6, UC_X86_REG_R8: 0})
    flag = struct.unpack('<I', uc.mem_read(DATA + 0x4a4, 4))[0]
    kept = bytes(uc.mem_read(DATA + 0x2e8, 16))
    out['ItemData flag +0x4a4 after merge'] = flag
    out['glyph block kept'] = kept.hex()
    out['merge emu error'] = err

    # the add-slot builder (0x5a2334-0x5a2354): flag 0 -> NULL -> read of address 9
    uc.mem_write(HOLDER, struct.pack('<Q', DATA))
    uc.mem_write(SLOTS + 0x130, struct.pack('<I', 1))
    err = run(uc, 0x5a2334, 0x5a2354, {UC_X86_REG_R15: HOLDER, UC_X86_REG_R13: 0,
                                       UC_X86_REG_RSI: SLOTS, UC_X86_REG_RCX: 1})
    out['add-slot read (0x5a2350)'] = err or 'ok (reads the glyph block)'
    return out


def counts(client, it):
    msg = bytes.fromhex(client.unpack(oracle.load_table(os.path.join(os.environ.get('WILDSTAR_ORACLE_DIR') or os.path.expanduser('~/.local/share/bezgelor/re/ghidra'), 'message_table.csv'))[0x111], bytes.fromhex(it['payload_hex']))['struct'])
    glyph = struct.unpack_from('<I', msg, 0x30)[0]
    return {'label': it['label'], 'RandomGlyphData': glyph, 'base': it['base'], 'limit': it['limit'],
            'client slot count as sent': slot_count(client, glyph, it['base'], it['limit']),
            'client slot count with bits 3-5 cleared': slot_count(client, glyph & ~0x38, it['base'], it['limit'])}


def main():
    exe = os.environ.get('WILDSTAR_CLIENT_EXE') or os.path.expanduser(
        '~/.local/share/bezgelor/client/Client64/WildStar64.exe')
    odir = os.environ.get('WILDSTAR_ORACLE_DIR') or os.path.expanduser('~/.local/share/bezgelor/re/ghidra')
    client = oracle.Client(exe)
    table = oracle.load_table(os.path.join(odir, 'message_table.csv'))
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    circuit = None
    if '--circuit' in sys.argv:
        circuit = bytes.fromhex(sys.argv[sys.argv.index('--circuit') + 1])
        args = [a for a in args if a != sys.argv[sys.argv.index('--circuit') + 1]]
    items = json.load(open(args[0]))
    for it in items:
        if 'base' in it:
            print(json.dumps(counts(client, it), indent=1))
            continue
        o = analyse(client, table, it['label'], it['payload_hex'], circuit, it.get('family', 1))
        print(json.dumps(o, indent=1))


if __name__ == '__main__':
    main()
