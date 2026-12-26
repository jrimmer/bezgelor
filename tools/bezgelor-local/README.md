# bezgelor-local

Windows x86-64 proof for the DRED Local Server plugin. The Rust supervisor speaks
version 1 of DRED's private JSON line protocol. It owns the world lock and
controls one Windows worker at a time. The worker uses the same embedded Python
runtime as the extractor. The only direct Rust dependency is serde_json for
the request and response frames.

## Build and test

Use a clean Windows checkout with Rust 1.93 or newer and a production Windows
release in `_build/prod/rel/bezgelor`. The complete recipe, including the
Elixir and OTP versions, is in
[windows-proof.yml](../../.github/workflows/windows-proof.yml).

```powershell
cargo test --locked --manifest-path tools/bezgelor-local/Cargo.toml
cargo build --locked --release --manifest-path tools/bezgelor-local/Cargo.toml
./deploy/windows/assemble.ps1 "$env:RUNNER_TEMP/staging"
```

Assembly needs a fresh absolute RUNNER_TEMP directory, curl and 7-Zip.
`bezgelor-local.exe` includes the server, PostgreSQL 16, Python and the extractor.
The ZIP and its eight-byte length are part of the executable's signed digest.
The proof creates a second executable, `fixture.exe`, with simulated client
extraction, a browser form submitter and a character fixture. Never distribute it.

The Windows job builds [the driver](../../deploy/windows/dred.rs) as an example
against a pinned DRED checkout. It serves a disposable signed feed on loopback,
checks the clean package refuses a missing client, installs the fixture through
DRED, checks that a second supervisor is refused, creates the
local administrator, starts the realm, logs in via BotKit, stops and restarts,
then quits through DRED. The separate native smoke test checks backup and
restore. No client data, signing credentials or public accounts are needed.

## Local operation

For an isolated manual check, put the clean executable in an empty per-user
directory under `local-server/runtime` and run it with `--control-stdio`.
Send one JSON object per line. Increment the request number for every call.

```json
{"protocol":1,"request":1,"world":"personal","action":{"op":"status"},"selected":null}
{"protocol":1,"request":2,"world":"personal","action":{"op":"setup"},"selected":"C:\\Games\\WildStar\\Client64"}
```

Poll `status` while busy. Set `selected` to null after setup. Use only the
operations listed in `capabilities`. Create the first local login through the
one-time browser page. Allow the server to reach `running` before using
`play` or `portal`. After `stop`, wait for `stopped`. Closing the pipe
also requests shutdown. The proof requires free loopback ports 6600, 23115,
24000, 4000, 4002 and 55436 and a free drive letter for the private database.

Keep the sibling `personal` directory private. It contains the player's world,
database credentials, encryption key, saved client path and extracted game
files. Upgrades retain prior installations. Use a new test directory. Do not point it at existing saves.

## Testing a server upgrade

Set `BEZGELOR_SERVER_VERSION` at build time to match the signed distribution's
three-part version. Only a higher version on the configured runtime feed is
offered. Publishing a new catalogue plugin and publishing a new server are
independent operations. The CI driver exercises both server versions using
the same DRED plugin protocol, then logs back in to check the saved character.

DRED locks the stopped installation and verifies the new package. It starts
the candidate with `--prepare-update` in a fresh runtime directory and supplies
the previous personal directory on stdin. The worker copies the offline
PostgreSQL 16 world, runs migrations on the copy and checks the server before
shutting it down. Only then can DRED select the candidate. No test or public
login is required. Leave room for the old and new installations including
extracted game data. Major database changes require a separate migration.

## Before distribution

Validate extraction, character creation, entering the world and persistence
with a real 16042 client on Windows. The CI fixture cannot prove those steps.
Review licenses, storage requirements and recovery, then configure production
package signing and a distribution feed. The proof does not publish a package.

## Contributor workspace

Open Developer and choose Check status to ask the helper about the disposable
world. Creating it extracts the selected client into a new directory and
initialises a fresh database and secrets. Create its login separately. Only
one world can use the local services at a time. Stop that world before
starting the other one. A test snapshot and a personal backup use separate
directories and can only be made or restored with the database stopped.
Restoring keeps the previous world as another recovery point.

Check local services probes the HTTP health port and the auth, realm and world
listeners. These results describe local connectivity. The separate Windows
integration test uses BotKit to verify login and character selection.
Upgrades migrate a copy of each active world. Recovery points remain with
the runtime version that created them.
