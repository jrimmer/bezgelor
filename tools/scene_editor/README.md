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

The names it shows (creatures, spells, objectives, client texts) and the example stage are filled in by `build.py`
from the client's tables; run it again after the ids change.

The data is also written by `tools/research/hycrest_insurrection.py`: a change made here has to go into that generator
too, or its next run takes it back.
