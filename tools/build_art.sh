#!/usr/bin/env bash
# Builds the Core art for one variant and packs it:
#   GODOT=/path/to/godot tools/build_art.sh hd|sd
# Needs assets/cache (tools/fetch_assets.py or the skycadet2-sources mirror), Blender 4.x
# with NumPy (Ubuntu: apt install blender python3-numpy) and Python 3 with NumPy + Pillow.
# Writes dlc/core/** (imported into the project) and export/packs/core-<variant>-v<N>.pck.
set -euo pipefail
cd "$(dirname "$0")/.."
V="${1:-hd}"
G="${GODOT:?set GODOT to the Godot 4.3 editor binary}"
BLENDER="${BLENDER:-blender}"
case "$V" in hd) AO=2048 ;; sd) AO=1024 ;; *) echo "variant must be hd or sd"; exit 2 ;; esac
mkdir -p build export/packs
echo "== textures ($V)"
python3 -I tools/make_textures.py --variant "$V"
echo "== SC-320 model (ambient occlusion ${AO}px)"
if ! "$BLENDER" -b --factory-startup -P tools/blender/airliner.py -- --out dlc/core/sc320 --ao "$AO" --samples 16 > "build/blender-$V.log" 2>&1; then
  tail -40 "build/blender-$V.log"; exit 1
fi
grep -q "sc320 done" "build/blender-$V.log" || { tail -40 "build/blender-$V.log"; exit 1; }
echo "== import"
GODOT="$G" tools/import_art.sh
echo "== pack"
timeout 600 "$G" --headless --path . -s res://tools/build_packs.gd -- --variant "$V" --out export/packs 2>&1 | grep -E "^pack |build_packs|ERROR" | grep -v 'Parameter "m"'
test -f "export/packs/core-$V.json"
