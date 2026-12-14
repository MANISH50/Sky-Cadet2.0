#!/usr/bin/env python3
"""Builds the Core art pack's textures from the CC0 sources in assets/cache.

    python3 tools/make_textures.py --variant hd|sd

Writes (inside the Godot project, ready for `godot --import`):
  dlc/core/terrain/layers_albedo.png  8 ground layers stacked top to bottom:
                                      albedo RGB + height in alpha
  dlc/core/terrain/layers_nrah.png    normal X, normal Y, roughness, ambient occlusion
  dlc/core/props/*.png                bark, concrete (+ normal), asphalt
  their .import files (VRAM-compressed for phones and desktops, with mipmaps)
  data/credits.json                   who made each texture (shown on the Credits screen)

Layer order (must match shaders/terrain.gdshader): grass, meadow, forest, dirt, rock,
cliff, gravel, sand. Standard ("sd") uses 512 px slices, HD 1024 px.
"""
import argparse
import json
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from godot_uid import uid_for  # noqa: E402

LAYERS = ["grass", "meadow", "forest", "dirt", "rock", "cliff", "gravel", "sand"]
SIZE = {"hd": 1024, "sd": 512}
PROP_SIZE = {"hd": 1024, "sd": 512}
# Mean brightness each layer is matched to (sRGB 0..1), so the photo sets sit together.
TARGET_LUMA = {"grass": 0.30, "meadow": 0.37, "forest": 0.24, "dirt": 0.33,
               "rock": 0.42, "cliff": 0.40, "gravel": 0.44, "sand": 0.56}
# A little extra colour for the grass layers (photo scans are often grey-green).
SATURATE = {"grass": 1.12, "meadow": 1.05}
PAD = 64

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)


def find_map(folder, name):
    for ext in (".png", ".jpg", ".jpeg", ".exr"):
        p = os.path.join(folder, name + ext)
        if os.path.exists(p):
            return p
    return None


def to_float(img):
    a = np.asarray(img)
    if a.dtype == np.uint16 or img.mode in ("I;16", "I;16B", "I"):
        return a.astype(np.float32) / 65535.0
    return a.astype(np.float32) / 255.0


def resize_tiling(a, n):
    """Resizes a seamless texture without breaking its seams: wrap-pad, resize, crop."""
    h, w = a.shape[:2]
    pad = PAD
    pw = ((pad, pad), (pad, pad)) + (((0, 0),) if a.ndim == 3 else ())
    big = np.pad(a, pw, mode="wrap")
    scale = n / float(w)
    out_size = int(round((w + 2 * pad) * scale))
    chans = [big] if a.ndim == 2 else [big[..., c] for c in range(a.shape[2])]
    res = []
    for c in chans:
        im = Image.fromarray(c.astype(np.float32), mode="F")
        im = im.resize((out_size, out_size), Image.LANCZOS)
        res.append(np.asarray(im))
    r = np.stack(res, axis=-1) if len(res) > 1 else res[0]
    p = int(round(pad * scale))
    return np.clip(r[p:p + n, p:p + n], 0.0, 1.0)


def luma(rgb):
    return rgb[..., 0] * 0.2126 + rgb[..., 1] * 0.7152 + rgb[..., 2] * 0.0722


def load_layer(cache, name, n):
    folder = os.path.join(cache, name)
    alb_p = find_map(folder, "albedo")
    if alb_p is None:
        sys.exit("missing albedo for %s in %s" % (name, folder))
    alb = to_float(Image.open(alb_p).convert("RGB"))
    alb = resize_tiling(alb, n)
    gain = TARGET_LUMA.get(name, 0.35) / max(float(luma(alb).mean()), 1e-3)
    alb = alb * min(max(gain, 0.6), 1.8)
    if name in SATURATE:
        l = luma(alb)[..., None]
        alb = l + (alb - l) * SATURATE[name]
    alb = np.clip(alb, 0.0, 1.0)
    hp = find_map(folder, "height")
    if hp:
        im = Image.open(hp)
        if im.mode.startswith("I"):
            hgt = np.asarray(im).astype(np.float32)
            hgt /= max(float(hgt.max()), 1.0)
        else:
            hgt = to_float(im.convert("L"))
        hgt = resize_tiling(hgt, n)
        lo, hi = np.percentile(hgt, 1), np.percentile(hgt, 99)
        hgt = np.clip((hgt - lo) / max(hi - lo, 1e-4), 0.0, 1.0)
    else:
        hgt = np.clip(luma(alb) / max(float(luma(alb).max()), 1e-3), 0.0, 1.0)
    nor = find_map(folder, "normal")
    nrm = resize_tiling(to_float(Image.open(nor).convert("RGB")), n)[..., :2] if nor else np.full((n, n, 2), 0.5, np.float32)
    rp = find_map(folder, "rough")
    rough = resize_tiling(to_float(Image.open(rp).convert("L")), n) if rp else np.full((n, n), 0.85, np.float32)
    ap = find_map(folder, "ao")
    ao = resize_tiling(to_float(Image.open(ap).convert("L")), n) if ap else np.ones((n, n), np.float32)
    a = np.concatenate([alb, hgt[..., None]], axis=-1)
    b = np.concatenate([nrm, rough[..., None], ao[..., None]], axis=-1)
    return a, b


def save_png(arr, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    Image.fromarray((np.clip(arr, 0, 1) * 255.0 + 0.5).astype(np.uint8)).save(path, optimize=False, compress_level=6)


def write_import(png_path, res_path, kind, normal=False, slices=0):
    if kind == "array":
        text = """[remap]

importer="2d_array_texture"
type="CompressedTexture2DArray"
uid="%s"

[deps]

source_file="%s"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
slices/horizontal=1
slices/vertical=%d
""" % (uid_for(res_path), res_path, slices)
    else:
        text = """[remap]

importer="texture"
type="CompressedTexture2D"
uid="%s"

[deps]

source_file="%s"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/normal_map=%d
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
""" % (uid_for(res_path), res_path, 1 if normal else 2)
    with open(png_path + ".import", "w") as f:
        f.write(text)


def credits(lock, sources):
    uses = {e["id"]: e.get("use", e["id"]) for e in sources.get("textures", [])}
    out = []
    for tid, t in sorted(lock.get("textures", {}).items()):
        out.append({"id": tid, "use": uses.get(tid, tid).split(":")[-1].strip().capitalize(),
                    "name": t.get("asset", tid).replace("_", " ").title(), "author": t.get("author", ""),
                    "source": {"polyhaven": "Poly Haven", "ambientcg": "ambientCG"}.get(t.get("source", ""), t.get("source", "")),
                    "licence": t.get("licence", "CC0"), "page": t.get("page", "")})
    return {"about": "Generated by tools/make_textures.py from assets/sources.lock.json.", "textures": out}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--variant", choices=["hd", "sd"], default="hd")
    ap.add_argument("--cache", default=os.path.join(ROOT, "assets", "cache"))
    ap.add_argument("--out", default=os.path.join(ROOT, "dlc", "core"))
    args = ap.parse_args()
    n = SIZE[args.variant]
    A, B = [], []
    for name in LAYERS:
        a, b = load_layer(args.cache, name, n)
        A.append(a)
        B.append(b)
        print("layer %-7s ok (%d px)" % (name, n))
    tdir = os.path.join(args.out, "terrain")
    for fname, stack in (("layers_albedo.png", A), ("layers_nrah.png", B)):
        p = os.path.join(tdir, fname)
        save_png(np.concatenate(stack, axis=0), p)
        write_import(p, "res://dlc/core/terrain/" + fname, "array", slices=len(LAYERS))
    pdir = os.path.join(args.out, "props")
    ps = PROP_SIZE[args.variant]
    props = [("bark", "albedo", "bark_albedo.png", False), ("concrete", "albedo", "concrete_albedo.png", False),
             ("concrete", "normal", "concrete_normal.png", True), ("asphalt", "albedo", "asphalt_albedo.png", False)]
    for tid, mp, fname, is_normal in props:
        src = find_map(os.path.join(args.cache, tid), mp)
        if src is None:
            print("skip %s (no %s map)" % (fname, mp))
            continue
        arr = resize_tiling(to_float(Image.open(src).convert("RGB")), ps)
        if mp == "albedo" and tid in ("concrete", "asphalt"):
            # Even brightness, and most of the photo's warm cast removed: pads read as grey
            # concrete next to the grass instead of sand.
            arr = arr * (0.5 / max(float(luma(arr).mean()), 1e-3))
            lum = luma(arr)[..., None]
            arr = np.clip(lum + (arr - lum) * 0.3, 0, 1)
        p = os.path.join(pdir, fname)
        save_png(arr, p)
        write_import(p, "res://dlc/core/props/" + fname, "tex", normal=is_normal)
        print("prop %-20s ok (%d px)" % (fname, ps))
    lock = json.load(open(os.path.join(ROOT, "assets", "sources.lock.json")))
    sources = json.load(open(os.path.join(ROOT, "assets", "sources.json")))
    with open(os.path.join(ROOT, "data", "credits.json"), "w") as f:
        json.dump(credits(lock, sources), f, indent=1, ensure_ascii=False)
        f.write("\n")
    print("done: %s" % args.out)


if __name__ == "__main__":
    main()
