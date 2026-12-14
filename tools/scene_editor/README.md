# Scene editor (Hycrest Insurrection stages)

`index.html` is a single page, without a server, for the stages of `hycrest-insurrection.json` (`routes.stages`): the
scenes of a stage (`id`, `on`, `do`), their trigger and their actions (spawn, say, talking_head, aura, timer, ...), an
estimated timeline, and the stage's JSON to copy.

- Open it in Chrome or Edge (from WSL: `\\wsl$\<distribution>\home\<user>\bezgelor\tools\scene_editor\index.html`).
- "Datei öffnen" loads the instance file; "Speichern" writes it back in place (File System Access API), "Datei
  herunterladen" saves a copy. The file is written as `json.dumps(indent=1)` writes it, with numbers as they stand
  (`-1190.0` stays `-1190.0`), so an unchanged stage leaves the file byte for byte the same.
- Positions: paste the output of the position chat command (`x y z yaw`) into "Position einfügen".
- Fields the editor has no form for stay as they are, as JSON under "weitere Felder".
- The server reads the data at start: restart it after a change.

Search: the panel "Suchen" finds creatures and spells by name, description or id in your client's tables, and
asks Datacube (https://datacube.nexus, its public API) for a name or a Datacube link. Datacube numbers creatures as
the Jabbithole archive did, not as the server's Creature2 table, so the editor matches Datacube's English name to the
Creature2 ids of that name. A click on an id puts it into the field you were last in.

The tables for the search come from your own client and are not in the repository: build them once with

    python3 tools/scene_editor/build.py            # reads $BEZGELOR_DATA_DIR (default ~/.local/share/bezgelor/data)

which writes `names.js` next to the page (ignored by git) and refreshes the example stage. Without it the editor works,
with names only for the adventure's own ids.

The data is also written by `tools/research/hycrest_insurrection.py`: a change made here has to go into that generator
too, or its next run takes it back.
