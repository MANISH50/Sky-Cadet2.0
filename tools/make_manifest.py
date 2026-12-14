"""Merge freshly built packs into the manifest the app downloads.

    python3 tools/make_manifest.py --built export/packs [--existing old/manifest.json]
        [--assets release_assets.txt] [--commit SHA] --out export/packs/manifest.json

--built     folder with <id>-<variant>.json records from tools/build_packs.gd
--existing  the manifest now on the release (missing file = first publish)
--assets    names of the files now on the release, one per line

A published pack file never changes: when <id>-<variant>-v<N>.pck is already on the release
and in the old manifest, its old size and checksum stay and the new build is not uploaded
(bump "version" in dlc/<id>/pack.json to publish changed art). Writes next to --out:
  upload.txt  pack files to upload (new versions)
  keep.txt    pack files the release must keep (the current and the previous version)
"""
import argparse
import datetime
import glob
import json
import os
import re
import sys

PCK = re.compile(r"^([a-z0-9_]+)-(sd|hd)-v(\d+)\.pck$")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--built", required=True)
    ap.add_argument("--existing")
    ap.add_argument("--assets")
    ap.add_argument("--commit", default="")
    ap.add_argument("--out", required=True)
    a = ap.parse_args()

    old = {"format": 1, "packs": []}
    if a.existing and os.path.exists(a.existing):
        with open(a.existing) as f:
            old = json.load(f)
    assets = set()
    if a.assets and os.path.exists(a.assets):
        with open(a.assets) as f:
            assets = {ln.strip() for ln in f if ln.strip()}
    old_packs = {p["id"]: p for p in old.get("packs", []) if isinstance(p, dict) and "id" in p}

    built = {}
    for path in sorted(glob.glob(os.path.join(a.built, "*-*.json"))):
        with open(path) as f:
            r = json.load(f)
        if not all(k in r for k in ("id", "variant", "version", "file", "bytes", "sha256")):
            continue
        built.setdefault(r["id"], []).append(r)
    if not built:
        print("make_manifest: no built packs in %s" % a.built)
        return 1

    packs, upload, keep = [], [], set()
    for pid, recs in sorted(built.items()):
        versions = {r["version"] for r in recs}
        if len(versions) != 1:
            print("make_manifest: %s variants have different versions %s" % (pid, sorted(versions)))
            return 1
        version = versions.pop()
        prev = old_packs.get(pid, {})
        if int(prev.get("version", 0)) > version:
            print("make_manifest: %s version %d is lower than the published %s" % (pid, version, prev.get("version")))
            return 1
        r0 = recs[0]
        entry = {"id": pid, "title": r0.get("title", pid), "about": r0.get("about", ""), "version": version,
                 "full": bool(r0.get("full", False)), "min_app": int(r0.get("min_app", 1)), "variants": {}}
        for r in sorted(recs, key=lambda x: x["variant"]):
            pv = prev.get("variants", {}).get(r["variant"], {}) if int(prev.get("version", 0)) == version else {}
            if pv.get("file") == r["file"] and r["file"] in assets:
                entry["variants"][r["variant"]] = {"file": pv["file"], "bytes": pv["bytes"], "sha256": pv["sha256"]}
            else:
                entry["variants"][r["variant"]] = {"file": r["file"], "bytes": r["bytes"], "sha256": r["sha256"]}
                upload.append(r["file"])
            keep.add(r["file"])
        # Phones part-way through downloading the previous version can still finish it.
        if int(prev.get("version", 0)) < version:
            for pv in prev.get("variants", {}).values():
                if pv.get("file"):
                    keep.add(pv["file"])
        packs.append(entry)
    # Packs that were not rebuilt this time stay as they were.
    for pid, p in sorted(old_packs.items()):
        if pid not in built:
            packs.append(p)
            for pv in p.get("variants", {}).values():
                keep.add(pv.get("file", ""))

    man = {"format": 1, "generated": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
           "commit": a.commit, "packs": packs}
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    with open(a.out, "w") as f:
        json.dump(man, f, indent=1)
        f.write("\n")
    d = os.path.dirname(os.path.abspath(a.out))
    with open(os.path.join(d, "upload.txt"), "w") as f:
        f.write("".join(u + "\n" for u in upload))
    with open(os.path.join(d, "keep.txt"), "w") as f:
        f.write("".join(k + "\n" for k in sorted(keep) if k))
    for p in packs:
        sizes = ", ".join("%s %.1f MB" % (v, p["variants"][v]["bytes"] / 1048576.0) for v in sorted(p["variants"]))
        print("manifest: %s v%d (%s)" % (p["id"], p["version"], sizes))
    print("upload: %s" % (", ".join(upload) or "nothing new"))
    return 0


def stale(assets, keep):
    """Pack files on the release that no manifest needs any more."""
    return sorted(n for n in assets if PCK.match(n) and n not in keep)


if __name__ == "__main__":
    sys.exit(main())
