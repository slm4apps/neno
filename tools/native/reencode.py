#!/usr/bin/env python3
"""Converts a training file (*.npairs) from 12-byte chunks (abi.py v2) to the fixed instruction groups of groups.py, WITHOUT regenerating rows:
the target is decoded with the existing code (abi.decode_code), written again with the new group bytes (strings and children unchanged), and decoded back
(round-trip check: same ops, same strings, same children). A row with an op that has no group (groups.UNRESOLVED) or anything unknown is refused and counted, never written.
Usage: reencode.py IN.npairs OUT.npairs [--rows N] [--target linux-arm64|linux-x86|macos-arm64]   (default linux-arm64: groups.py, byte for byte as before)"""
import struct, sys, collections
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parents[0] / "format"), str(HERE.parents[0] / "assemble")]
import abi, pairs, groups


class Refused(Exception):
    pass


KEYLEN = 4                                      # bytes of a group that find its candidates (arm64: one instruction word; x86: 2 bytes, groups are of any length)
INDEX = collections.defaultdict(list)           # first bytes -> groups that can begin with them (data words are zero, template constants fixed)
def set_target(t):
    global groups, KEYLEN, INDEX
    import importlib
    groups = importlib.import_module({"linux-arm64": "groups", "linux-x86": "groups_x86", "macos-arm64": "groups_mac"}[t])
    KEYLEN = 2 if t == "linux-x86" else 4
    INDEX = collections.defaultdict(tuple)
    _tmp = collections.defaultdict(list)
    for _n, (_b, _o, _l) in groups.BUILT.items():
        if _n in ("goto", "end_of_body") or _n.endswith("@test"):
            continue
        _tmp[_b[:KEYLEN]].append(_n)           # a group shorter than the key (x86: the one byte nop) is found by its whole bytes
    INDEX = {k: tuple(v) for k, v in _tmp.items()}
set_target("linux-arm64")


def encode_ops(ops):
    out = bytearray()
    for o in ops:
        if o not in groups.BYTES or groups.KIND.get(o) == "unresolved":
            raise Refused(f"no group for op {o}")
        out += groups.BYTES[o]
    return bytes(out)


def decode_ops(code):
    """new code -> op names, or Refused. Every data word must be zero (the template constant of a phrase call is part of the match)."""
    ops, i = [], 0
    while i < len(code):
        hit = None
        for n in dict.fromkeys(INDEX.get(code[i:i + KEYLEN], ()) + (INDEX.get(code[i:i + 1], ()) if KEYLEN < 4 else ())):
            b, offs, _ = groups.BUILT[n]
            if code[i:i + len(b)] != b:
                continue
            hit = n if hit is None else Refused(f"ambiguous at {i}: {hit} {n}")
        if hit is None:
            raise Refused(f"unknown bytes at {i}: {code[i:i + 8].hex()}")
        if isinstance(hit, Refused):
            raise hit
        ops.append(hit)
        i += len(groups.BYTES[hit])
    return ops


def convert_unit(u):
    ops = abi.decode_code(u.code)
    code = encode_ops(ops)
    return pairs.RawUnit(code, u.strings, tuple(convert_unit(c) for c in u.children))


def check_unit(old, new):
    if decode_ops(new.code) != abi.decode_code(old.code) or new.strings != old.strings or len(new.children) != len(old.children):
        raise Refused("round trip differs")
    for a, b in zip(old.children, new.children):
        check_unit(a, b)


def convert_pair(p):
    if p.kind == "ASK":
        return p
    u = convert_unit(p.unit)
    check_unit(p.unit, u)
    return pairs.Pair(p.ctx, p.src, p.kind, p.line, u, p.text)


def read_rows(path, limit):
    data = Path(path).read_bytes()
    if not data.startswith(pairs.MAGIC):
        raise pairs.FormatError("not a pair file")
    i, out = len(pairs.MAGIC), []
    while i < len(data) and len(out) < limit:
        (n,) = struct.unpack_from("<I", data, i)
        i += 4
        out.append(pairs.parse_pair(list(struct.unpack_from(f"<{n}H", data, i))))
        i += 2 * n
    return out


def main():
    if "--target" in sys.argv:
        i = sys.argv.index("--target"); set_target(sys.argv[i + 1]); del sys.argv[i:i + 2]
    a = [x for x in sys.argv[1:] if not x.startswith("--")]
    limit = int(sys.argv[sys.argv.index("--rows") + 1]) if "--rows" in sys.argv else 10 ** 9
    if "--rows" in sys.argv:
        a.remove(sys.argv[sys.argv.index("--rows") + 1])
    rows = read_rows(a[0], limit)
    out, refused, before, after, ob, oa = [], collections.Counter(), [], [], [], []
    for p in rows:
        try:
            q = convert_pair(p)
        except Refused as e:
            refused[str(e)[:60]] += 1
            continue
        out.append(q)
        t0, t1 = pairs.print_pair(p), pairs.print_pair(q)
        before.append(len(t0)); after.append(len(t1)); ob.append(len(pairs.output_tokens(p))); oa.append(len(pairs.output_tokens(q)))
        assert pairs.parse_pair(t1) == q
    pairs.write_pairs(a[1], out)
    n = max(1, len(out))
    print(f"rows read {len(rows)}, converted {len(out)}, refused {sum(refused.values())}: {dict(refused.most_common(8))}")
    print(f"tokens per row (input + target): before {sum(before) / n:.1f}, after {sum(after) / n:.1f}, factor {sum(after) / max(1, sum(before)):.2f}; longest row before {max(before)}, after {max(after)}")
    print(f"target tokens per row: before {sum(ob) / n:.1f}, after {sum(oa) / n:.1f}, factor {sum(oa) / max(1, sum(ob)):.2f}; longest target before {max(ob)}, after {max(oa)}")
    # reading the written file back gives the same rows
    again = read_rows(a[1], 10 ** 9)
    print("written file read back identical:", again == out)


if __name__ == "__main__":
    main()
