#!/usr/bin/env bash
# Assemble only from a clean Linux release and a relocatable PostgreSQL 16 tree.
# Usage: package.sh RELEASE PG_ROOT SUPERVISOR OUTPUT
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.." || exit 1
if [[ $# != 4 || $(uname -sm) != "Linux x86_64" ]]; then
    echo "Expected Linux x86_64 and RELEASE PG_ROOT SUPERVISOR OUTPUT" >&2
    exit 2
fi
release=$1 pg=$2 supervisor=$3 output=$4
test -x "$release/bin/bezgelor"
test -f "$release"/lib/bezgelor_portal-*/priv/static/cache_manifest.json
test -x "$release"/erts-*/bin/beam.smp
test -x "$supervisor"
[[ $(LD_LIBRARY_PATH="$pg/lib" "$pg/bin/postgres" --version) == "postgres (PostgreSQL) 16."* ]]
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
root=$stage/package
mkdir -p "$root/pgsql/bin"
cp -a "$pg"/{lib,share} "$root/pgsql/"
cp "$pg"/bin/{postgres,pg_ctl,initdb,pg_dump,pg_restore,psql} "$root/pgsql/bin/"
# A fixed-prefix PostgreSQL can work on the build host, then fail at initdb
# on player machines. Probe the layout after relocating it to the package.
cp "$pg/bin/pg_config" "$root/pgsql/bin/"
for option in --sharedir --pkglibdir; do
    dir=$(LD_LIBRARY_PATH="$root/pgsql/lib" "$root/pgsql/bin/pg_config" "$option")
    if [[ $dir != "$root/pgsql/"* || ! -d $dir ]]; then
        echo "PostgreSQL $option did not relocate into the package" >&2
        exit 1
    fi
done
rm "$root/pgsql/bin/pg_config"
cp -a "$release" "$root/server"
for dir in archive terrain tbl_extractor extract; do
    mkdir -p "$root/tools/$dir"
    cp tools/"$dir"/*.py "$root/tools/$dir/"
done
cp LICENSE NOTICE tools/linux/mkstart.py deploy/windows/{local.exs,local.py,client.py,account.py} "$root/"
tar -C "$root" -czf "$stage/payload.tar.gz" .
python3 -I - "$supervisor" "$stage/payload.tar.gz" "$output" <<'PY'
from pathlib import Path
import shutil
import struct
import sys

helper, archive, output = map(Path, sys.argv[1:])
n = archive.stat().st_size
if helper.stat().st_size + n + 8 > 256 * 1024 * 1024:
    sys.exit("Package exceeds DRED download limit")
with output.open("xb") as out:
    for path in (helper, archive):
        with path.open("rb") as part:
            shutil.copyfileobj(part, out)
    out.write(struct.pack("<Q", n))
output.chmod(0o700)
PY
sha256sum "$output"
