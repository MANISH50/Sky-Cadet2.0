#!/usr/bin/env bash
# Imports the generated art into the Godot project in two passes: textures first, then the
# models that use them. (Imported in one pass, a model can be read before its texture is
# ready, and Godot then makes a second, uncompressed copy of the texture.)
#   GODOT=/path/to/Godot_v4.3-stable_linux.x86_64 tools/import_art.sh
set -euo pipefail
cd "$(dirname "$0")/.."
G="${GODOT:?set GODOT to the Godot 4.3 editor binary}"
mapfile -t models < <(find dlc -name '*.gltf' 2>/dev/null | sort)
# The texture copies Godot would make for a model: <dir>/<model>_<image name>.png.
copies() {
  python3 -I - "$1" <<'PY'
import json, os, sys
p = sys.argv[1]
d, b = os.path.dirname(p), os.path.basename(p).split(".gltf")[0]
for im in json.load(open(p)).get("images", []):
    name = im.get("name") or os.path.splitext(os.path.basename(im.get("uri", "")))[0]
    if name:
        print(os.path.join(d, "%s_%s.png" % (b, name)))
PY
}
restore() {
  for f in "${models[@]}"; do
    [ -f "$f.hold" ] && mv "$f.hold" "$f"
    [ -f "$f.import.hold" ] && mv "$f.import.hold" "$f.import"
  done
  return 0
}
trap restore EXIT
for f in "${models[@]}"; do
  mv "$f" "$f.hold"
  [ -f "$f.import" ] && mv "$f.import" "$f.import.hold"
  # A model's own imported files, and any texture copy an earlier one-pass import made
  # (Godot names those <model>_<image>.png).
  b=$(basename "$f" .gltf)
  rm -f .godot/imported/"$b".gltf-*
  for img in $(copies "$f.hold"); do rm -f "$img" "$img.import"; done
done
echo "import pass 1: textures"
timeout 900 "$G" --headless --import --path . > /dev/null 2>&1 || true
restore
echo "import pass 2: models (${#models[@]})"
timeout 900 "$G" --headless --import --path . 2>&1 | grep -E "ERROR|SCRIPT ERROR" || true
for f in "${models[@]}"; do
  b=$(basename "$f" .gltf)
  if ! ls .godot/imported/"$b".gltf-*.scn > /dev/null 2>&1; then
    echo "::error::$f was not imported"; exit 1
  fi
  for img in $(copies "$f"); do
    if [ -f "$img" ]; then
      echo "::error::$f made its own texture copy ($img): a texture it uses was not imported first"; exit 1
    fi
  done
done
echo "art imported"
