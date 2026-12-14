#!/usr/bin/env python3
"""Fill the scene editor's data from your own extracted client data.

    python3 tools/scene_editor/build.py [--data-dir DIR] [--names names.json]

--data-dir is the directory tools/extract/extract_all.py wrote (default: $BEZGELOR_DATA_DIR, else
~/.local/share/bezgelor/data). From its creatures.json, spells.json, Spell4Base.json and texts.json
this writes, next to index.html:

  names.js   every named creature (Creature2 id, name, description) and every spell (Spell4 id,
             name, description), for the editor's search and for the names it shows. Client data:
             it is not committed (.gitignore); each user builds it from their own client.

and rewrites in index.html the line `const EXAMPLE = ...;` (the intro stage, routes.stages.418
of hycrest-insurrection.json). With --names (a JSON file {"creatures", "spells", "objectives",
"texts"}: id -> name), it also rewrites `const NAMES = ...;`, the small list the page carries for
the adventure's own ids.
"""
import argparse
import json
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HERE = Path(__file__).resolve().parent
PAGE = HERE / "index.html"
DATA = ROOT / "apps/bezgelor_data/priv/data/instances/hycrest-insurrection.json"


def default_data_dir():
    env = os.environ.get("BEZGELOR_DATA_DIR")
    if env:
        return Path(env)
    base = os.environ.get("XDG_DATA_HOME") or os.path.join(os.path.expanduser("~"), ".local", "share")
    return Path(base) / "bezgelor" / "data"


def rows(path, key):
    with open(path, encoding="utf-8") as f:
        data = json.load(f)
    return data[key] if isinstance(data, dict) else data


def names_js(data_dir):
    texts = rows(data_dir / "texts.json", "texts")
    text = lambda i: texts.get(str(i)) if i else None
    creatures = []
    for c in rows(data_dir / "creatures.json", "creatures"):
        name = text(c.get("name_text_id"))
        if name:
            creatures.append([c["id"], name, c.get("description") or ""])
    base = {}
    base_file = data_dir / "Spell4Base.json"
    if base_file.exists():
        base = {b["ID"]: text(b.get("localizedTextIdName")) for b in rows(base_file, "spell4base")}
    spells = []
    for s in rows(data_dir / "spells.json", "spells"):
        name = base.get(s.get("base_spell_id")) or ""
        if name or s.get("description"):
            spells.append([s["id"], name, s.get("description") or ""])
    body = json.dumps({"creatures": creatures, "spells": spells}, ensure_ascii=False, separators=(",", ":"))
    (HERE / "names.js").write_text(
        "// Built by tools/scene_editor/build.py from your own client data. Not committed.\n"
        "window.SCENE_NAMES = " + body + ";\n", encoding="utf-8")
    return len(creatures), len(spells)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data-dir", type=Path, default=default_data_dir())
    ap.add_argument("--names")
    args = ap.parse_args()

    page = PAGE.read_text(encoding="utf-8")
    if args.names:
        names = json.loads(Path(args.names).read_text(encoding="utf-8"))
        page = re.sub(r"const NAMES = .*?;\n", lambda _: "const NAMES = " + json.dumps(names, ensure_ascii=False, sort_keys=True) + ";\n", page, count=1)
    text = DATA.read_text(encoding="utf-8")
    intro = re.search(r'\n   "418": \{.*?\n   \}', text, re.S).group(0).strip()
    page = re.sub(r"const EXAMPLE = .*?;\n", lambda _: "const EXAMPLE = " + json.dumps(intro) + ";\n", page, count=1)
    PAGE.write_text(page, encoding="utf-8")

    if (args.data_dir / "creatures.json").exists():
        c, s = names_js(args.data_dir)
        print("names.js: %d creatures, %d spells" % (c, s))
    else:
        print("no creatures.json in %s: names.js not written (pass --data-dir)" % args.data_dir)


if __name__ == "__main__":
    main()
