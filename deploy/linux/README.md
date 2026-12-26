# Local Server on Linux x86-64

The package combines the native supervisor, a Linux OTP release, PostgreSQL 16
and extraction tools. The shared worker and protocol test live in
[deploy/windows](../windows). Linux uses system Python 3, tar and gzip.
Only the game uses Wine. DRED stores the database and extracted data under
the player's profile, outside the game and package directories.

## Build two test packages

Use a clean checkout on an x86-64 Linux build host. Start with the pinned
Elixir and Erlang toolchains, Rust 1.93 or newer, and a relocatable PostgreSQL
16 tree with bin, lib and share directories. Build the latter from the
[PostgreSQL 16.16 source archive](https://www.postgresql.org/ftp/source/v16.16/)
with a C toolchain, Perl, make, bzip2 and zlib headers. The script checks the
archive digest and installs only into the specified fresh directory.

```bash
export PG_ROOT="$(mktemp -d)/pgsql"
deploy/linux/postgres.sh /path/to/postgresql-16.16.tar.bz2 "$PG_ROOT"
```
Build from a clean tree without client data or personal configuration.

From the repository root, build portal assets and the release. For a local
world, the player supplies the data at setup.

```bash
set -e
export MIX_ENV=prod
mix deps.get --only prod --check-locked
mix compile
(cd apps/bezgelor_portal && mix assets.setup && mix assets.deploy)
mix release bezgelor --overwrite
python3 -IB deploy/linux/test_local.py
python3 -IB deploy/windows/test_update.py
cargo test --locked --manifest-path tools/bezgelor-local/Cargo.toml
proof=$(mktemp -d)
for name in base new; do
    version=0.1.0
    if [ "$name" = new ]; then version=0.1.1; fi
    BEZGELOR_SERVER_VERSION=$version cargo build --release --locked \
        --manifest-path tools/bezgelor-local/Cargo.toml
    deploy/linux/package.sh _build/prod/rel/bezgelor "$PG_ROOT" \
        tools/bezgelor-local/target/release/bezgelor-local "$proof/$name.bin"
done
```

These versions exercise the update path with the same server code. Never
publish either test package. A public package needs a release version and
a separately signed manifest covering the entire executable and payload.

## Exercise the DRED host

Set DRED_APP to the absolute path of the app directory in a scratch DRED
checkout with Local Server support. Set WILDSTAR_CLIENT_DIR to an absolute
Client64 path in a private test installation of build 16042 with English
Patch archives. Use an ordinary desktop account with xdg-open, a browser
and a working 64-bit Wine installation. WILDSTAR_PREFIX overrides WINEPREFIX.
The launcher looks for wine, wine64, then umu-run with GE-Proton.
The Wine prefix needs its usual Z drive mapping to the Linux filesystem.

```bash
mkdir -p "$DRED_APP/core/examples"
cp deploy/windows/dred.rs "$DRED_APP/core/examples/dred.rs"
cargo build --locked --manifest-path "$DRED_APP/Cargo.toml" -p dred-core --example dred
(cd "$proof" && "$DRED_APP/target/debug/examples/dred")
```

The debug driver serves a test signature on loopback. It installs the base
package, extracts the client's tables and terrain, then opens a one-use local
account page. Use throwaway credentials. After the first startup it stops the
world, upgrades a copy, verifies the selected version and original database,
and opens WildStar. Sign in to the local realm. After leaving the game, create
a file named quit in the proof directory from another terminal. The driver
checks that the six local ports are free. It also stops after 30 minutes.

Keep the proof directory private. It contains the local login database, keys,
and data extracted from your game. Remove it once testing is complete.
