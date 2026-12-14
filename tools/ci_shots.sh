#!/usr/bin/env bash
# CI render check: real Vulkan rendering on the CPU (xvfb + Mesa lavapipe). Takes the look
# screenshots at High and Lite (tests/screenshots.gd SHOTS=premium), saves them as JPEG in $1 and, with UPLOAD=1, puts them on
# the skycadet2-ci-shots pre-release (so they can be reviewed without the artifact store).
#   GODOT=... tools/ci_shots.sh /tmp/shots
set -euo pipefail
cd "$(dirname "$0")/.."
G="${GODOT:?set GODOT}"
OUT="${1:-/tmp/shots}"
mkdir -p "$OUT"
ICD=$(ls /usr/share/vulkan/icd.d/lvp_icd*.json 2>/dev/null | head -1)
run() {  # quality level (0 Lite .. 3 Ultra), premium scenes, file prefix
  D="$OUT/q$1"; mkdir -p "$D"
  QUALITY="$1" SHOTS=premium PREMIUM_ONLY="$2" VK_ICD_FILENAMES="$ICD" timeout 1800 \
    xvfb-run -a -s "-screen 0 1920x1080x24" "$G" --path . --rendering-method mobile \
    res://tests/screenshots.tscn -- "$D" 2>&1 | grep -E 'SCRIPT ERROR|SHADER ERROR' || true
  for f in "$D"/*.png; do [ -f "$f" ] && mv "$f" "$OUT/q$1_$(basename "$f")"; done
  rmdir "$D" 2>/dev/null || true
}
run 2 "climb_wide,cruise_orbit,final_orbit,runway_wide,final_cockpit,sunset_orbit,night_orbit,rain_wide"
run 0 "final_orbit,runway_wide"
python3 - "$OUT" <<'PY'
import sys, glob, os
from PIL import Image
d = sys.argv[1]
for p in glob.glob(os.path.join(d, "*.png")):
    Image.open(p).convert("RGB").save(p[:-4] + ".jpg", quality=85)
    os.remove(p)
PY
n=$(ls "$OUT"/*.jpg 2>/dev/null | wc -l)
echo "render check: $n screenshots"
[ "$n" -ge 9 ] || { echo "::error::Render check made only $n screenshots"; exit 1; }
if [ "${UPLOAD:-0}" = "1" ]; then
  R="${GITHUB_REPOSITORY:?}"
  gh release view skycadet2-ci-shots -R "$R" > /dev/null 2>&1 || gh release create skycadet2-ci-shots -R "$R" --prerelease \
    --title "SkyCadet 2.0 render check (latest CI screenshots)" --notes "Screenshots from the latest CI run, rendered on the CPU. Replaced on every run."
  gh release upload skycadet2-ci-shots -R "$R" "$OUT"/*.jpg --clobber
fi
