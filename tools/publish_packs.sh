#!/usr/bin/env bash
# CI: publish the built packs to a GitHub release the app downloads from.
#   GH_TOKEN=... GITHUB_REPOSITORY=owner/repo tools/publish_packs.sh export/packs [tag]
# New pack files go up first, then manifest.json, then pack files no manifest needs are
# removed. Finally the manifest and the smallest pack are downloaded again through the
# public address and checked against their SHA-256.
set -euo pipefail
cd "$(dirname "$0")/.."
D="${1:-export/packs}"
TAG="${2:-skycadet2-packs-dev}"
R="${GITHUB_REPOSITORY:?set GITHUB_REPOSITORY}"
if ! gh release view "$TAG" -R "$R" > /dev/null 2>&1; then
  gh release create "$TAG" -R "$R" --prerelease --title "SkyCadet 2.0 art packs ($TAG)" \
    --notes "Art packs the SkyCadet 2.0 app downloads (manifest.json lists them). Built by CI from this repository; do not edit by hand."
fi
gh release view "$TAG" -R "$R" --json assets --jq '.assets[].name' > "$D/assets.txt"
rm -rf "$D/old" && mkdir -p "$D/old"
if grep -qx manifest.json "$D/assets.txt"; then
  gh release download "$TAG" -R "$R" -p manifest.json -D "$D/old"
fi
python3 -I tools/make_manifest.py --built "$D" --existing "$D/old/manifest.json" --assets "$D/assets.txt" \
  --commit "${GITHUB_SHA:-}" --out "$D/manifest.json"
while read -r f; do
  [ -n "$f" ] || continue
  echo "uploading $f"
  gh release upload "$TAG" -R "$R" "$D/$f" --clobber
done < "$D/upload.txt"
gh release upload "$TAG" -R "$R" "$D/manifest.json" --clobber
while read -r f; do
  if [[ "$f" =~ ^[a-z0-9_]+-(sd|hd)-v[0-9]+\.pck$ ]] && ! grep -qx "$f" "$D/keep.txt"; then
    echo "removing old $f"
    gh release delete-asset "$TAG" "$f" -R "$R" -y || true
  fi
done < "$D/assets.txt"
# Check what a phone will get.
BASE="https://github.com/$R/releases/download/$TAG"
curl -fsSL --retry 4 -o "$D/check_manifest.json" "$BASE/manifest.json"
cmp "$D/check_manifest.json" "$D/manifest.json"
read -r FILE SHA < <(python3 -I -c "
import json,sys
m=json.load(open(sys.argv[1]))
v=min((v for p in m['packs'] for v in p['variants'].values()), key=lambda v: v['bytes'])
print(v['file'], v['sha256'])" "$D/manifest.json")
curl -fsSL --retry 4 -o "$D/check.pck" "$BASE/$FILE"
echo "$SHA  $D/check.pck" | sha256sum -c -
rm -f "$D/check.pck"
echo "::notice::Packs published to $TAG: $(python3 -I -c "
import json,sys
m=json.load(open(sys.argv[1]))
print('; '.join('%s v%d (%s)' % (p['id'], p['version'], ', '.join('%s %.1f MB' % (k, v['bytes']/1048576) for k, v in sorted(p['variants'].items()))) for p in m['packs']))" "$D/manifest.json")"
