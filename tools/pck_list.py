"""List the files in a Godot 4 .pck and refuse code.

    python3 tools/pck_list.py export/packs/core-hd-v1.pck [--quiet]

Exit code 1 if the pack holds anything that is code (scripts, native libraries) or does
not parse. Reads the pack directory only (format 2, Godot 4.x).
"""
import struct
import sys

CODE = (".gd", ".gdc", ".cs", ".gdextension", ".so", ".dll", ".dylib", ".jar", ".dex", ".aar", ".wasm", ".js", ".py")


def read_dir(path):
    with open(path, "rb") as f:
        if f.read(4) != b"GDPC":
            raise ValueError("not a Godot pack")
        fmt, major, minor, patch = struct.unpack("<4I", f.read(16))
        if fmt != 2:
            raise ValueError("pack format %d (expected 2)" % fmt)
        flags, = struct.unpack("<I", f.read(4))
        base, = struct.unpack("<Q", f.read(8))
        f.read(16 * 4)
        count, = struct.unpack("<I", f.read(4))
        out = []
        for _ in range(count):
            n, = struct.unpack("<I", f.read(4))
            name = f.read(n).rstrip(b"\0").decode("utf-8")
            off, size = struct.unpack("<QQ", f.read(16))
            f.read(16)  # md5
            f.read(4)   # flags
            out.append((name, size))
        return (major, minor, patch), flags, out


def main():
    path = sys.argv[1]
    quiet = "--quiet" in sys.argv
    try:
        ver, flags, files = read_dir(path)
    except Exception as e:  # noqa: BLE001
        print("%s: %s" % (path, e))
        return 1
    bad = [n for n, _ in files if n.lower().endswith(CODE)]
    if not quiet:
        print("%s: Godot %d.%d.%d pack, %d files" % ((path,) + ver + (len(files),)))
        for n, s in files:
            print("  %10d  %s" % (s, n))
    for n in bad:
        print("CODE IN PACK: %s" % n)
    if flags & 1:
        print("pack is encrypted: not expected")
        return 1
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
