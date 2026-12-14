#!/usr/bin/env python3
"""Download the CC0 source art listed in assets/sources.json.

Run from the repository root:
  python3 tools/fetch_assets.py                 # resolve and download from Poly Haven / ambientCG
  python3 tools/fetch_assets.py --mirror URL    # use the mirrored tarball instead (cloud sessions)
  python3 tools/fetch_assets.py --make-tar OUT  # pack assets/cache + the lock into a tarball

For each entry it takes the first candidate that exists, else the best search match, then
pins the exact files (URL, SHA-256, size) in assets/sources.lock.json. When the lock already
pins an entry, the same files are downloaded again and their hashes must match.
Writes assets/cache/<id>/<map>.<ext> and assets/fetch_report.json. Exit code 1 if any entry
could not be fetched.
"""
import argparse
import hashlib
import io
import json
import math
import os
import shutil
import sys
import tarfile
import time
import urllib.error
import urllib.request
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = os.path.join(ROOT, "assets", "sources.json")
LOCK = os.path.join(ROOT, "assets", "sources.lock.json")
CACHE = os.path.join(ROOT, "assets", "cache")
REPORT = os.path.join(ROOT, "assets", "fetch_report.json")
UA = "asset-fetch/1.0 (python-urllib)"

# Which file in a source belongs to which of our map names.
MAP_KEYS = {
    "albedo": ["diffuse", "diff", "albedo", "color", "basecolor", "base color"],
    "normal": ["nor_gl", "normalgl", "normal_gl", "normal"],
    "rough": ["rough", "roughness"],
    "ao": ["ao", "ambientocclusion", "ambient occlusion", "occlusion"],
    "height": ["displacement", "disp", "height"],
}


def log(*a):
    print(*a, flush=True)


def http_get(url: str, tries: int = 3, timeout: int = 60) -> bytes:
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA})
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            last = e
            if e.code in (400, 403, 404, 410):
                break
        except Exception as e:  # noqa: BLE001 - network errors of any kind are retried
            last = e
        time.sleep(1.5 * (i + 1))
    raise RuntimeError(f"GET {url} failed: {last}")


def http_json(url: str):
    return json.loads(http_get(url).decode("utf-8"))


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


# ---------------------------------------------------------------- Poly Haven

_ph_index = None


def ph_index() -> dict:
    global _ph_index
    if _ph_index is None:
        _ph_index = http_json("https://api.polyhaven.com/assets?t=textures")
    return _ph_index


def _norm(s: str) -> str:
    return s.lower().replace(" ", "").replace("_", "").replace("-", "")


def ph_resolve(slug: str, res: str, maps: list) -> dict:
    """Return {map: {url, ext}} for a Poly Haven texture, or raise."""
    files = http_json(f"https://api.polyhaven.com/files/{slug}")
    if not isinstance(files, dict) or not files:
        raise RuntimeError(f"polyhaven {slug}: no files")
    out = {}
    for m in maps:
        found = None
        for key, val in files.items():
            if _norm(key) in [_norm(k) for k in MAP_KEYS[m]] and isinstance(val, dict):
                found = val
                break
        if found is None:
            continue
        by_res = found.get(res) or found.get(res.lower()) or found.get(res.upper())
        if not by_res:
            # Take the nearest resolution that exists (prefer smaller).
            keys = sorted([k for k in found.keys() if k[:-1].isdigit()], key=lambda k: int(k[:-1]))
            want = int(res[:-1])
            smaller = [k for k in keys if int(k[:-1]) <= want]
            pick = smaller[-1] if smaller else (keys[0] if keys else None)
            by_res = found.get(pick) if pick else None
        if not by_res:
            continue
        prefer = ["png", "jpg"] if m == "height" else ["jpg", "png"]
        for ext in prefer:
            if ext in by_res and isinstance(by_res[ext], dict) and by_res[ext].get("url"):
                out[m] = {"url": by_res[ext]["url"], "ext": ext}
                break
    if "albedo" not in out or "normal" not in out:
        raise RuntimeError(f"polyhaven {slug}: missing albedo/normal (have {sorted(out)})")
    return out


def ph_search(spec: dict) -> str:
    idx = ph_index()
    best, best_score = None, -1e9
    for slug, info in idx.items():
        words = " ".join([slug.replace("_", " "), str(info.get("name", ""))] + list(info.get("tags", [])) + list(info.get("categories", []))).lower()
        score = 0.0
        for w in spec.get("any", []):
            if w.lower() in words:
                score += 10.0
        if score <= 0:
            continue
        for w in spec.get("none", []):
            if w.lower() in words:
                score -= 100.0
        score += math.log10(1.0 + float(info.get("download_count", 0)))
        if score > best_score:
            best, best_score = slug, score
    if best is None or best_score < 0:
        raise RuntimeError(f"polyhaven search found nothing for {spec}")
    return best


def ph_authors(slug: str) -> str:
    info = ph_index().get(slug, {})
    a = info.get("authors", {})
    return ", ".join(sorted(a.keys())) if isinstance(a, dict) else str(a)


# ---------------------------------------------------------------- ambientCG

def acg_zip_url(asset_id: str, res: str) -> str:
    r = res.upper()
    try:
        data = http_json(f"https://ambientcg.com/api/v2/full_json?id={asset_id}&include=downloadData")
        assets = data.get("foundAssets", [])
        if not assets:
            raise RuntimeError("not found")
        cats = assets[0]["downloadFolders"]["default"]["downloadFiletypeCategories"]["zip"]["downloads"]
        for d in cats:
            if str(d.get("attribute", "")).upper() == f"{r}-JPG":
                return d["fullDownloadPath"]
        raise RuntimeError(f"no {r}-JPG download")
    except Exception as e:  # noqa: BLE001
        log(f"   ambientcg api for {asset_id}: {e}; trying the direct link")
        return f"https://ambientcg.com/get?file={asset_id}_{r}-JPG.zip"


def acg_extract(zdata: bytes, maps: list) -> dict:
    z = zipfile.ZipFile(io.BytesIO(zdata))
    out = {}
    suffix = {"albedo": ["_color."], "normal": ["_normalgl."], "rough": ["_roughness."],
              "ao": ["_ambientocclusion."], "height": ["_displacement."]}
    for name in z.namelist():
        low = name.lower()
        for m in maps:
            if m in out:
                continue
            if any(s in low for s in suffix[m]):
                out[m] = (z.read(name), os.path.splitext(low)[1].lstrip("."))
    if "albedo" not in out or "normal" not in out:
        raise RuntimeError(f"ambientcg zip missing albedo/normal (have {sorted(out)})")
    return out


# ---------------------------------------------------------------- main fetch

def save(entry_id: str, m: str, ext: str, data: bytes) -> dict:
    d = os.path.join(CACHE, entry_id)
    os.makedirs(d, exist_ok=True)
    for old in os.listdir(d):
        if old.split(".")[0] == m:
            os.remove(os.path.join(d, old))
    p = os.path.join(d, f"{m}.{ext}")
    with open(p, "wb") as f:
        f.write(data)
    return {"file": f"{m}.{ext}", "sha256": sha256(data), "bytes": len(data)}


def fetch_entry(e: dict, pinned: dict | None) -> dict:
    res, maps = e.get("res", "2k"), e["maps"]
    tried = []
    # A pinned choice stays only while sources.json still lists it (or it came from a search);
    # dropping an asset from the candidates picks a new one.
    listed = [list(c) for c in e.get("candidates", [])]
    if pinned and pinned.get("via") != "search" and [pinned["source"], pinned["asset"]] not in listed:
        log(f"   {pinned['source']}:{pinned['asset']} is no longer listed: choosing again")
        pinned = None
    if pinned:
        cands = [[pinned["source"], pinned["asset"]]]
    else:
        cands = list(e.get("candidates", []))
    for src, asset in cands:
        try:
            log(f"   try {src}:{asset}")
            files = {}
            if src == "polyhaven":
                urls = ph_resolve(asset, res, maps)
                for m, u in urls.items():
                    data = http_get(u["url"])
                    files[m] = save(e["id"], m, u["ext"], data) | {"url": u["url"]}
                lock = {"source": src, "asset": asset, "page": f"https://polyhaven.com/a/{asset}",
                        "author": ph_authors(asset) if not pinned else pinned.get("author", ""), "licence": "CC0", "files": files}
            elif src == "ambientcg":
                url = acg_zip_url(asset, res)
                zdata = http_get(url)
                for m, (data, ext) in acg_extract(zdata, maps).items():
                    files[m] = save(e["id"], m, ext, data)
                lock = {"source": src, "asset": asset, "page": f"https://ambientcg.com/view?id={asset}",
                        "author": "ambientCG (Lennart Demes)", "licence": "CC0", "zip": url, "zip_sha256": sha256(zdata), "files": files}
            else:
                raise RuntimeError(f"unknown source {src}")
            if pinned:
                for m, f in pinned.get("files", {}).items():
                    got = files.get(m)
                    if got is None or got["sha256"] != f["sha256"]:
                        raise RuntimeError(f"pinned hash mismatch for {e['id']}/{m}")
            return lock
        except Exception as ex:  # noqa: BLE001
            tried.append(f"{src}:{asset}: {ex}")
            log(f"     no: {ex}")
    if not pinned and e.get("search"):
        try:
            slug = ph_search(e["search"])
            log(f"   search picked polyhaven:{slug}")
            urls = ph_resolve(slug, res, maps)
            files = {}
            for m, u in urls.items():
                files[m] = save(e["id"], m, u["ext"], http_get(u["url"])) | {"url": u["url"]}
            return {"source": "polyhaven", "asset": slug, "page": f"https://polyhaven.com/a/{slug}",
                    "author": ph_authors(slug), "licence": "CC0", "files": files, "via": "search"}
        except Exception as ex:  # noqa: BLE001
            tried.append(f"search: {ex}")
    raise RuntimeError("; ".join(tried))


def sources_hash() -> str:
    with open(SOURCES, "rb") as f:
        return sha256(f.read())


def cmd_fetch() -> int:
    with open(SOURCES) as f:
        src = json.load(f)
    lock = {}
    if os.path.exists(LOCK):
        with open(LOCK) as f:
            lock = json.load(f).get("textures", {})
    out, report, bad = {}, {"ok": [], "failed": {}}, 0
    for e in src["textures"]:
        log(f"== {e['id']} ({e['use']})")
        try:
            out[e["id"]] = fetch_entry(e, lock.get(e["id"]))
            report["ok"].append(f"{e['id']} <- {out[e['id']]['source']}:{out[e['id']]['asset']} {sorted(out[e['id']]['files'])}")
        except Exception as ex:  # noqa: BLE001
            bad += 1
            report["failed"][e["id"]] = str(ex)
            log(f"   FAILED {e['id']}: {ex}")
    with open(LOCK, "w") as f:
        json.dump({"sources_sha256": sources_hash(), "textures": out}, f, indent=1, sort_keys=True)
        f.write("\n")
    with open(REPORT, "w") as f:
        json.dump(report, f, indent=1)
    log(json.dumps(report, indent=1))
    return 1 if bad else 0


def cmd_mirror(url: str) -> int:
    data = http_get(url, timeout=300)
    if os.path.isdir(CACHE):
        shutil.rmtree(CACHE)
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:*") as t:
        for m in t.getmembers():
            if m.name.startswith("/") or ".." in m.name.split("/") or not (m.isfile() or m.isdir()):
                raise RuntimeError(f"unsafe path in mirror: {m.name}")
        t.extractall(os.path.join(ROOT, "assets"), filter="data")
    log(f"mirror unpacked into {CACHE}")
    return 0


def cmd_make_tar(out: str) -> int:
    with tarfile.open(out, "w") as t:
        t.add(CACHE, arcname="cache")
        t.add(LOCK, arcname="sources.lock.json")
    log(f"wrote {out} ({os.path.getsize(out) // 1024} KB)")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--mirror", help="download and unpack a mirrored tarball instead of the origin sites")
    ap.add_argument("--make-tar", help="write assets/cache and the lock into this tarball")
    a = ap.parse_args()
    if a.mirror:
        return cmd_mirror(a.mirror)
    if a.make_tar:
        return cmd_make_tar(a.make_tar)
    return cmd_fetch()


if __name__ == "__main__":
    sys.exit(main())
