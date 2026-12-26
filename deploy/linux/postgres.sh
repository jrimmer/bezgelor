#!/usr/bin/env bash
# Build a relocatable private PostgreSQL tree without installing anything system-wide.
set -euo pipefail
if [[ $# != 2 ]]; then
    echo "Usage: $0 postgresql-16.16.tar.bz2 OUTPUT" >&2
    exit 2
fi
archive=$(realpath "$1")
dest=$(realpath -m "$2")
[[ ! -e $dest ]] || { echo "Use a fresh output directory" >&2; exit 1; }
sha=9d5cd8633043b75740d5d59749c6b7365e6aeb53c47098b1a5e80bb18f87881a
printf '%s  %s\n' "$sha" "$archive" | sha256sum -c -
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tar -C "$work" -xjf "$archive"
cd "$work/postgresql-16.16"
./configure --prefix=/opt/pgsql --without-icu --without-readline --disable-rpath
make -j"${JOBS:-4}"
make install DESTDIR="$work/out"
make -C contrib -j"${JOBS:-4}"
make -C contrib install DESTDIR="$work/out"
cp COPYRIGHT "$work/out/opt/pgsql/share/"
mv -T "$work/out/opt/pgsql" "$dest"
