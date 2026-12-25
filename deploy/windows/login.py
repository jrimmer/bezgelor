"""Confirm the saved fixture reaches character select over the loopback game protocol."""
import asyncio
import os
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent / "tools"))
from bezgelor_botkit import Bot


async def check():
    async with Bot("127.0.0.1", world_host="127.0.0.1") as bot:
        info = await bot.login("smoke@example.org", os.environ["PROOF_PASSWORD"])
        if (info.host, info.port) != ("127.0.0.1", 24000):
            raise RuntimeError("The local realm must advertise the loopback world")
        characters = (await bot.characters()).characters
        if [c.name for c in characters] != ["TestHero"]:
            raise RuntimeError("Expected exactly the seeded character")
        print("Loopback login and character select passed")


async def main():
    await asyncio.wait_for(check(), 40)


asyncio.run(main())
