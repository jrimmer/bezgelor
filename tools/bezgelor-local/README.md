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
files. The proof has no upgrade, recovery or backup controls yet. Use a new
test directory. Do not point it at existing saves.

## Before distribution

Validate extraction, character creation, entering the world and persistence
with a real 16042 client on Windows. The CI fixture cannot prove those steps.
Review licenses, storage requirements and recovery, then configure production
package signing and a distribution feed. The proof does not publish a package.
