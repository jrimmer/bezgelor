#!/usr/bin/env python3
"""The teleporter drill over the network: every teleporter step with a mover, played by a bot kit client
against a running server, as a player must play it (bez-8ta3).

The in-zone drill (apps/bezgelor_world/test/bezgelor_world/zone/objective_teleports_drill_test.exs) decides
each case: where the player stands or walks, the unit to use and where the move must land. Run it with
DRILL_PLAN=<file> to write those cases; this script plays them, one at a time, through the real login, the
world server and the client's own messages:

    * the quest is put at the step with the tester command `!quest step <quest> <index>` (the steps before
      it done), after `!quest reset`;
    * the player is sent to the case's spot with `!teleport coordinates`;
    * a unit is used only if the server showed it (ServerEntityCreate) and the player stands within its
      reach (the activate spell's range, else 5 m), with ClientActivateUnitCast (a ClientSideInteraction
      prompt answered yes, as its window does); a walk-in pad or area is walked onto; a portal is clicked
      (ClientEntityInteract, instance portal);
    * the move must come (a world change, or the player put somewhere else in the same world), land where
      the data says (within --land-tolerance metres), and the step must be credited (its objective update).

The account needs the tester commands (`!quest step`, `!teleport coordinates`, `!character level`): a
server whose instance gives everyone the Tester role, or one running with `gm_commands_for_all` (dev).
Two characters are used, an Exile and a Dominion veteran-start human warrior, made on the first run; a
quest for one faction is played by that faction's character, the rest by the Exile.

    PYTHONPATH=tools/botkit python3 tools/objective_teleports/network_drill.py \
        --host 192.0.2.10 --email drill-1@vm1.example --password-file secret --plan plan.json --out results.json
"""

from __future__ import annotations

import argparse
import asyncio
import contextlib
import json
import math
import sys
import time
from pathlib import Path

from bezgelor_botkit import client_messages as cm
from bezgelor_botkit import events as ev
from bezgelor_botkit import opcodes as op
from bezgelor_botkit.bitstream import BitWriter
from bezgelor_botkit.client import Bot, BotError

REPO = Path(__file__).resolve().parents[2]
QUESTS = REPO / "apps/bezgelor_data/priv/data/quests.json"
# CharacterCreation rows: veteran-start human warriors (factions 167 Exile, 166 Dominion).
CREATIONS = {"exile": 339, "dominion": 359}
NAMES = {"exile": "Drillexile", "dominion": "Drilldominion"}
DEFAULT_REACH = 5.0
PORTAL_INTERACTION = 0x24
CSI_STARTED, CSI_SUCCEEDED = 3, 1


def dist(a, b) -> float:
    return math.sqrt(sum((x - y) ** 2 for x, y in zip(a, b)))


def flat(a, b) -> float:
    """Horizontal distance (a GM teleport puts the player on the floor under the point)."""
    return math.hypot(a[0] - b[0], a[2] - b[2])


def quest_factions() -> dict[int, str]:
    """Quest2 questPlayerFactionEnum: 0 Exile, 1 Dominion, anything else both (played by the Exile)."""
    data = json.loads(QUESTS.read_text())
    rows = data["quest2"] if isinstance(data, dict) else data
    return {r["ID"]: {0: "exile", 1: "dominion"}.get(r.get("questPlayerFactionEnum"), "exile") for r in rows}


def activate_unit_cast(cast_id: int, unit_id: int):
    return op.ClientActivateUnitCast, BitWriter().u32(cast_id).u32(unit_id).to_bytes()


def csi_answer(server_cast_id: int, response: int):
    return op.ClientSpellClientSideInteraction, BitWriter().u32(server_cast_id).bits(response, 3).u32(0).to_bytes()


class Drill:
    def __init__(self, bot: Bot, tolerance: float, verbose: bool):
        self.bot = bot
        self.tolerance = tolerance
        self.verbose = verbose
        self.chat: list[str] = []
        self.cast_id = 1000
        # The last position the server put the player at (a server-controlled SetPosition: a teleport).
        self.put_at: tuple | None = None
        self.puts: list[tuple] = []

    def log(self, text: str) -> None:
        if self.verbose:
            print(f"    {text}", flush=True)

    async def command(self, line: str, expect: str | None = None, timeout: float = 6.0) -> str:
        """Say a tester command; return the server's first reply line containing `expect` ('' if none)."""
        start = len(self.chat)
        await self.bot.say("!" + line)
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            for text in self.chat[start:]:
                if expect is None or expect in text:
                    return text
            await asyncio.sleep(0.1)
        return ""

    async def collect_chat(self) -> None:
        async for event in self.bot.events(messages=True):
            if isinstance(event, ev.ChatReceived):
                self.chat.append(event.message.text or "")
                self.log(f"chat: {event.message.text}")
            elif isinstance(event, ev.MessageReceived) and event.name == "ServerEntityCommand":
                m, me = event.decoded, self.bot.me
                if m is not None and me is not None and m.guid == me.guid and m.server_controlled:
                    for c in m.commands:
                        if c.command == 2 and "vector" in c.fields:  # SetPosition
                            self.put_at = tuple(c.fields["vector"])
                            self.puts.append(self.put_at)
                            # The client takes the server's position for its own unit (an in-world
                            # teleport: ServerLoadingScreen without a world change); the kit keeps the
                            # unit where it walked, so it would walk on from the old spot.
                            me.position = self.put_at
            if isinstance(event, ev.MessageReceived) and self.verbose:
                if any(k in event.name for k in ("MovementControl", "LoadingScreen", "ChangeWorld", "Teleport", "EntityCommand", "SetPosition")):
                    me = self.bot.me
                    mine = me is not None and str(me.guid) in repr(event.decoded)
                    if mine or "EntityCommand" not in event.name:
                        self.log(f"msg {event.name}: {repr(event.decoded)[:1200]}")

    async def settle(self, timeout: float = 20.0) -> None:
        """Wait until the player stops moving (an Eldan pad flies the player along a path; a world loads)."""
        deadline = time.monotonic() + timeout
        last, since = None, time.monotonic()
        while time.monotonic() < deadline:
            me = self.bot.me
            if self.bot.in_world and me is not None:
                if last is None or dist(me.position, last) > 0.3:
                    last, since = me.position, time.monotonic()
                elif time.monotonic() - since >= 1.5:
                    return
            await asyncio.sleep(0.2)

    async def go(self, world: int, at) -> str | None:
        """Teleport to `at` in `world`; None when there, else why not."""
        await self.settle()
        self.put_at = None
        x, y, z = at
        here = self.bot.me
        moving_world = self.bot.world.world_id != world
        entered = self.bot.expect(lambda e: isinstance(e, ev.EnteredWorld)) if moving_world else None
        await self.command(f"teleport coordinates {x:.2f} {y:.2f} {z:.2f} {world}", timeout=2.0)
        deadline = time.monotonic() + (60 if moving_world else 15)
        while time.monotonic() < deadline:
            me = self.bot.me
            arrived = any(flat(p, at) < 3.0 for p in self.puts)
            if me is not None and self.bot.in_world and self.bot.world.world_id == world and (arrived or flat(me.position, at) < 3.0):
                await asyncio.sleep(2.5)  # the units around the spot are created
                # Arriving there can itself be the step (walking into a wide EnterArea): the server then
                # moves the player on at once.
                if self.put_at is not None and flat(self.put_at, at) > 8.0:
                    return "triggered"
                return None
            await asyncio.sleep(0.2)
        if entered is not None:
            entered.cancel()
        me = self.bot.me
        return f"the GM teleport did not arrive (world {self.bot.world.world_id}, at {me and tuple(round(c, 1) for c in me.position)}; was {here and tuple(round(c, 1) for c in here.position)})"

    def unit_near(self, creature_id: int, at, radius: float = 10.0):
        found = [u for u in self.bot.world.units.values() if u.creature_id == creature_id and dist(u.position, at) <= radius]
        return min(found, key=lambda u: dist(u.position, at)) if found else None

    async def use(self, step) -> str | None:
        unit = self.unit_near(step["creature_id"], step["unit_at"])
        if unit is None:
            return f"the server showed no Creature2 {step['creature_id']} near {step['unit_at']}"
        d = dist(self.bot.me.position, unit.position)
        reach = step.get("reach") or DEFAULT_REACH
        if d > reach:
            return f"Creature2 {step['creature_id']} is {d:.1f} m away, past its reach ({reach} m): the client offers no click"
        self.cast_id += 1
        started = self.bot.expect(lambda e: isinstance(e, ev.SpellStarted) and e.message.caster_id == self.bot.me.guid)
        await self.bot.send(activate_unit_cast(self.cast_id, unit.guid))
        try:
            spell = await asyncio.wait_for(started, 2.0)
            # A ClientSideInteraction window: answered yes (harmless for a spell without one).
            await self.bot.send(csi_answer(spell.message.server_cast_id, CSI_STARTED))
            await self.bot.send(csi_answer(spell.message.server_cast_id, CSI_SUCCEEDED))
        except asyncio.TimeoutError:
            started.cancel()
        return None

    async def walk(self, path) -> None:
        """Walk the path; stop the moment the server puts the player somewhere else (a pad's teleport):
        a client does not walk on toward where it was going."""
        for p in path:
            if not self.bot.in_world or self.put_at is not None:
                return
            walk = asyncio.create_task(self.bot.move_to(tuple(p), timeout=15))
            while not walk.done():
                if self.put_at is not None or not self.bot.in_world:
                    walk.cancel()
                    with contextlib.suppress(BaseException):
                        await walk
                    return
                await asyncio.sleep(0.05)
            with contextlib.suppress(BotError):
                walk.result()

    async def click_portal(self, step) -> str | None:
        unit = self.unit_near(step["creature_id"], step["unit_at"])
        if unit is None:
            return f"the server showed no portal Creature2 {step['creature_id']}"
        d = dist(self.bot.me.position, unit.position)
        if d > (step.get("reach") or DEFAULT_REACH):
            return f"portal Creature2 {step['creature_id']} is {d:.1f} m away, past its reach"
        await self.bot.send(cm.entity_interact(unit.guid, PORTAL_INTERACTION))
        return None

    async def play(self, step) -> tuple[bool, str]:
        quest, index = step["quest"], step["index"]
        await self.command(f"quest reset {quest}", timeout=2.0)
        reply = await self.command(f"quest step {quest} {index}", expect="step")
        if "is at step" not in reply:
            return False, f"the quest could not be put at step {index}: {reply or 'no reply'}"

        start = step.get("stand") or step.get("start")
        credited = self.bot.expect(
            lambda e: isinstance(e, ev.QuestChanged) and e.quest_id == quest and e.objective_index == index and (e.progress or 0) > 0
        )
        self.puts = []
        why = await self.go(step["world"], start)
        if why not in (None, "triggered"):
            credited.cancel()
            return False, why

        before_world = self.bot.world.world_id
        origin = tuple(start)
        changed = self.bot.expect(lambda e: isinstance(e, ev.WorldChanged))

        action = step["action"]
        if why == "triggered":
            pass  # arriving at the spot played the step
        else:
            self.put_at = None
        if why == "triggered":
            pass
        elif action == "use":
            why = await self.use(step)
        elif action in ("walk", "pad", "portal_walk"):
            await self.walk(step["path"])
            why = None
        elif action == "portal_click":
            why = await self.click_portal(step)
        else:
            why = f"no network play for {action!r}"
        if why and why != "triggered":
            credited.cancel()
            changed.cancel()
            return False, why

        # The move: a world change, or put somewhere else in this world (not by our own walking).
        last_walked = tuple(step["path"][-1]) if step.get("path") else origin
        moved = None
        deadline = time.monotonic() + 12
        while time.monotonic() < deadline:
            if changed.done():
                await asyncio.sleep(0)
            me = self.bot.me
            if self.bot.in_world and me is not None:
                if self.bot.world.world_id != before_world:
                    moved = (self.bot.world.world_id, me.position)
                    break
                if self.put_at is not None and dist(self.put_at, last_walked) > 8.0 and dist(self.put_at, origin) > 8.0:
                    moved = (self.bot.world.world_id, self.put_at)
                    break
            await asyncio.sleep(0.2)
        changed.cancel()
        if moved is None:
            credited.cancel()
            return False, "no move came"

        world, at = moved
        to = step.get("to")
        into = step.get("into")
        await self.settle()
        world = self.bot.world.world_id
        # Where the server put the player (its SetPosition), else the client's position after a world load.
        at = self.put_at if (world == before_world and self.put_at is not None) else self.bot.me.position
        if isinstance(to, dict) and "world_id" in to and "position" in to:
            world = self.bot.world.world_id
            if world != to["world_id"]:
                credited.cancel()
                return False, f"landed in world {world}, the data says {to['world_id']}"
            off = dist(at, to["position"])
            if off > self.tolerance:
                credited.cancel()
                return False, f"landed {off:.1f} m from where the data says ({tuple(round(c, 1) for c in at)})"
        elif into is not None and world != into:
            credited.cancel()
            return False, f"the portal led to world {world}, not {into}"

        if action == "portal_click" or action == "portal_walk":
            credited.cancel()
            return True, f"moved to world {world}"
        try:
            await asyncio.wait_for(credited, 8.0)
        except asyncio.TimeoutError:
            return False, f"moved to world {world} at {tuple(round(c, 1) for c in at)}, but the step was not credited"
        return True, f"moved to world {world} at {tuple(round(c, 1) for c in at)} and credited"


async def run_faction(args, faction: str, steps: list[dict], results: dict) -> None:
    password = Path(args.password_file).read_text().strip()
    async with Bot(args.host, world_host=args.world_host) as bot:
        await bot.login(args.email, password)
        await bot.realms()
        listed = await bot.characters()
        character = next((c for c in listed.characters if c.name == NAMES[faction]), None)
        if character is None:
            character = await bot.create_character(NAMES[faction], CREATIONS[faction])
            print(f"created {character.name} (character {character.id})", flush=True)
        await bot.enter_world(character)
        drill = Drill(bot, args.land_tolerance, args.verbose)
        chat = asyncio.create_task(drill.collect_chat())
        await drill.command("character level 15", timeout=3.0)
        try:
            for key, candidates in group(steps).items():
                outcome = None
                for step in candidates:
                    try:
                        ok, why = await drill.play(step)
                    except Exception as error:  # one step's trouble must not end the run
                        ok, why = False, f"{type(error).__name__}: {error}"
                    outcome = (ok, why, step)
                    if ok:
                        break
                ok, why, step = outcome
                label = f"{step['objective']} (quest {step['quest']}, {step['kind']}, {step['action']})"
                results[f"{key[0]}:{key[1]}"] = {"objective": key[0], "kind": key[1], "quest": step["quest"], "faction": faction, "passed": ok, "detail": why, "passed_in_zone": step.get("passed_in_zone")}
                print(f"  {'PASS' if ok else 'FAIL'}  {label}: {why}", flush=True)
        finally:
            chat.cancel()


def group(steps: list[dict]) -> dict:
    out: dict = {}
    for s in steps:
        out.setdefault((s["objective"], s["kind"]), []).append(s)
    return out


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    p.add_argument("--host", required=True)
    p.add_argument("--world-host")
    p.add_argument("--email", required=True)
    p.add_argument("--password-file", required=True)
    p.add_argument("--plan", required=True, help="the in-zone drill's DRILL_PLAN file")
    p.add_argument("--out", help="write the results as JSON")
    p.add_argument("--only", type=int, action="append", help="objective id (repeatable)")
    p.add_argument("--land-tolerance", type=float, default=3.0)
    p.add_argument("--verbose", action="store_true")
    args = p.parse_args()

    steps = json.loads(Path(args.plan).read_text())["steps"]
    if args.only:
        steps = [s for s in steps if s["objective"] in args.only]
    factions = quest_factions()
    by_faction: dict[str, list[dict]] = {"exile": [], "dominion": []}
    for s in steps:
        by_faction[factions.get(s["quest"], "exile")].append(s)

    results: dict = {}
    for faction, fsteps in by_faction.items():
        if fsteps:
            print(f"== {faction}: {len(group(fsteps))} steps", flush=True)
            asyncio.run(run_faction(args, faction, fsteps, results))

    passed = sum(1 for r in results.values() if r["passed"])
    print(f"network drill: {len(results)} steps, {passed} passed, {len(results) - passed} failed", flush=True)
    if args.out:
        Path(args.out).write_text(json.dumps(results, indent=2))
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
