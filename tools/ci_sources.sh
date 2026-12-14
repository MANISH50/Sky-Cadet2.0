#!/usr/bin/env bash
# CI helper: make sure the CC0 source art for the current assets/sources.json is in
# assets/cache. It first tries the mirror on the skycadet2-sources release; if that copy is
# missing, it downloads from the origin sites (Poly Haven, ambientCG) and, with UPLOAD=1,
# puts a new mirror on the release. Needs GITHUB_REPOSITORY (and GH_TOKEN to upload).
set -euo pipefail
cd "$(dirname "$0")/.."
H=$(sha256sum assets/sources.json | cut -c1-12)
TAR="sources-$H.tar"
TMP="${RUNNER_TEMP:-/tmp}"
URL="https://github.com/$GITHUB_REPOSITORY/releases/download/skycadet2-sources/$TAR"
# The same CC0 set may already be mirrored by RotorCadet (MANISH50/Helicopter-Stimulator).
ALT="https://github.com/MANISH50/Helicopter-Stimulator/releases/download/rotorcadet-sources/$TAR"
if curl -fsSL --retry 3 -o "$TMP/$TAR" "$URL" || curl -fsSL --retry 3 -o "$TMP/$TAR" "$ALT"; then
  echo "Using the mirror $TAR"
  python3 tools/fetch_assets.py --mirror "file://$TMP/$TAR"
  exit 0
fi
echo "No mirror $TAR yet: downloading from the origin sites"
FAILED=0
python3 tools/fetch_assets.py || FAILED=1
cp assets/fetch_report.json "$TMP/fetch_report-$H.json"
if [ "${UPLOAD:-0}" = "1" ]; then
  gh release view skycadet2-sources >/dev/null 2>&1 || gh release create skycadet2-sources --prerelease \
    --title "SkyCadet 2.0 source art (CC0 mirror)" \
    --notes "Mirror of the CC0 textures listed in assets/sources.json (Poly Haven, ambientCG). Used by CI and cloud sessions to build the art packs."
  gh release upload skycadet2-sources "$TMP/fetch_report-$H.json" --clobber
fi
if [ "$FAILED" = "1" ]; then
  echo "::error::Some CC0 sources could not be fetched; see fetch_report-$H.json on the skycadet2-sources release."
  exit 1
fi
python3 tools/fetch_assets.py --make-tar "$TMP/$TAR"
cp assets/sources.lock.json "$TMP/sources-$H.lock.json"
if [ "${UPLOAD:-0}" = "1" ]; then
  gh release upload skycadet2-sources "$TMP/$TAR" "$TMP/sources-$H.lock.json" --clobber
  echo "::notice::Mirrored the CC0 sources as $TAR"
fi
