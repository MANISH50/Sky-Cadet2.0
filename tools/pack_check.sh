#!/usr/bin/env bash
# Checks built packs the way a phone uses them: copies the project without its dlc/ art,
# imports that copy, mounts the packs there and loads every file they list.
#   GODOT=/path/to/godot tools/pack_check.sh export/packs/core-hd-v1.pck [more.pck ...]
set -euo pipefail
cd "$(dirname "$0")/.."
G="${GODOT:?set GODOT to the Godot 4.3 editor binary}"
CLEAN="${PACK_CHECK_DIR:-${RUNNER_TEMP:-/tmp}/skycadet2-packcheck}"
rm -rf "$CLEAN"
mkdir -p "$CLEAN"
tar --exclude=./.git --exclude=./dlc --exclude=./.godot --exclude=./export --exclude=./assets/cache --exclude=./build -cf - . | tar -xf - -C "$CLEAN"
timeout 900 "$G" --headless --import --path "$CLEAN" > /dev/null 2>&1 || true
list=""
for p in "$@"; do
  python3 -I tools/pck_list.py "$p" --quiet
  list="$list${list:+,}$(cd "$(dirname "$p")" && pwd)/$(basename "$p")"
done
PCKS="$list" timeout 600 "$G" --headless --path "$CLEAN" -s res://tests/pack_check.gd 2>&1 | grep -E '^RESULT|SCRIPT ERROR|ERROR:' | grep -v 'Parameter "m"' | tee "$CLEAN/result.txt"
grep -q '^RESULT OK' "$CLEAN/result.txt"
