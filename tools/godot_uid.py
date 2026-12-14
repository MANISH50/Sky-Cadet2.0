"""Stable Godot resource UIDs for the art we generate.

Godot keeps the uid written in a file's .import, so giving every generated file a uid
derived from its res:// path makes rebuilt packs reference each other the same way on
every machine (a fresh import would otherwise pick random uids).
"""
import hashlib

# Same alphabet as Godot 4's ResourceUID::id_to_text: 'a'..'y' then '0'..'8' (base 34).
_CHARS = 25
_BASE = _CHARS + 9


def uid_for(res_path: str) -> str:
    n = int.from_bytes(hashlib.sha256(("skycadet2:" + res_path).encode()).digest()[:8], "big")
    n &= 0x7FFFFFFFFFFFFFFF
    n = n or 1
    txt = ""
    while n:
        c = n % _BASE
        txt = (chr(ord("a") + c) if c < _CHARS else chr(ord("0") + c - _CHARS)) + txt
        n //= _BASE
    return "uid://" + txt


if __name__ == "__main__":
    import sys
    for p in sys.argv[1:]:
        print(p, uid_for(p))
