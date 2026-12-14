#!/usr/bin/env python3
"""Fill the scene editor's name lists and example stage.

    python3 tools/scene_editor/build.py --names names.json

`names.json` holds {"creatures", "spells", "objectives", "texts"}: id -> English name, read from the client's tables
(Creature2, Spell4/Spell4Base, PublicEventObjective, LocalizedText) for the ids the adventure uses. The example stage
is routes.stages.418 of hycrest-insurrection.json. The page itself is index.html; this script rewrites the lines
`const NAMES = ...;` and `const EXAMPLE = ...;` in place.
"""
import argparse
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PAGE = Path(__file__).with_name("index.html")
DATA = ROOT / "apps/bezgelor_data/priv/data/instances/hycrest-insurrection.json"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--names", required=True)
    args = ap.parse_args()
    names = json.loads(Path(args.names).read_text(encoding="utf-8"))
    text = DATA.read_text(encoding="utf-8")
    m = re.search(r'\n   "418": \{.*?\n   \}', text, re.S)
    intro = m.group(0).strip()
    page = PAGE.read_text(encoding="utf-8")
    page = re.sub(r"const NAMES = .*?;\n", lambda _: "const NAMES = " + json.dumps(names, ensure_ascii=False, sort_keys=True) + ";\n", page, count=1)
    page = re.sub(r"const EXAMPLE = .*?;\n", lambda _: "const EXAMPLE = " + json.dumps(intro) + ";\n", page, count=1)
    PAGE.write_text(page, encoding="utf-8")


if __name__ == "__main__":
    main()
