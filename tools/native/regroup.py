#!/usr/bin/env python3
"""Converts a training file (*.npairs) from an older version of the instruction groups to the ones of this folder, WITHOUT regenerating rows: the code of every unit is read with the
old groups, written with the new ones and read back. Everything else in the row stays as it is. A row that cannot be read with the old groups is refused and counted, never written.
Usage: regroup.py table OLD_NATIVE_FOLDER TABLE.json [--target linux-arm64|linux-x86|macos-arm64]   both versions of the groups as one file (OLD_NATIVE_FOLDER: tools/native of an old checkout)
       regroup.py TABLE.json IN.npairs OUT.npairs                                                    convert; needs no assembler, so it runs on any machine"""
import array, collections, importlib.util, json, struct, sys, time
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parents[0] / "format"), str(HERE.parents[0] / "assemble")]

FILES = {"linux-arm64": "groups", "linux-x86": "groups_x86", "macos-arm64": "groups_mac"}


class Refused(Exception):
    pass


def table(a):
    target = "linux-arm64"
    if "--target" in a: i = a.index("--target"); target = a[i + 1]; del a[i:i + 2]
    def load(folder, name):
        spec = importlib.util.spec_from_file_location(name, Path(folder) / (FILES[target] + ".py"))
        m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
        return {n: b.hex() for n, b in m.BYTES.items()}
    t = {"target": target, "old": load(a[0], "old_groups"), "new": load(HERE, "new_groups")}
    Path(a[1]).write_text(json.dumps(t))
    print(f"{a[1]}: {target}, {len(t['old'])} old and {len(t['new'])} new groups, changed: {', '.join(sorted(n for n in t['old'] if t['old'][n] != t['new'].get(n)))}")


def reader(groups):
    """code -> group names; the fields are zero in a row, so a group is found by its exact bytes"""
    by = {}
    for n, b in groups.items(): by.setdefault(b[:4], []).append((b, n))
    for v in by.values(): v.sort(key=lambda t: -len(t[0]))
    short = [(b, n) for n, b in groups.items() if len(b) < 4]      # x86: the one byte nop
    def read(code):
        out, i = [], 0
        while i < len(code):
            hit = [(b, n) for b, n in by.get(code[i:i + 4], ()) if code.startswith(b, i)] or [(b, n) for b, n in short if code.startswith(b, i)]
            if not hit: raise Refused(f"unknown bytes at {i}: {code[i:i + 8].hex()}")
            if len(hit) > 1 and hit[0][0] == hit[1][0]: raise Refused(f"two groups with the same bytes: {hit[0][1]} {hit[1][1]}")
            out.append(hit[0][1]); i += len(hit[0][0])
        return out
    return read


def convert(a):
    import pairs
    t = json.loads(Path(a[0]).read_text()); old, new = ({n: bytes.fromhex(b) for n, b in t[k].items()} for k in ("old", "new"))
    read_old, read_new = reader(old), reader(new)
    changed = {n for n in old if old[n] != new.get(n)}
    used, bad, done, touched, grown, longest, t0, memo = collections.Counter(), collections.Counter(), 0, 0, 0, 0, time.time(), {}
    def unit(u):
        c = memo.get(u.code)
        if c is None:
            names = read_old(u.code); code = b"".join(new[n] for n in names)
            if read_new(code) != names: raise Refused("round trip differs")
            memo[u.code] = c = (code, tuple(n for n in names if n in changed))
        used.update(c[1])
        return pairs.RawUnit(c[0], u.strings, tuple(unit(k) for k in u.children))
    with open(a[1], "rb") as r, open(a[2], "wb") as f:
        if r.read(len(pairs.MAGIC)) != pairs.MAGIC: sys.exit("not a pair file")
        f.write(pairs.MAGIC)
        while head := r.read(4):
            x = array.array("H", r.read(2 * struct.unpack("<I", head)[0])).tolist(); p = pairs.parse_pair(x)
            if list(pairs.print_pair(p)) != x: bad["the row is not written back as it was read"] += 1; continue
            try: q = p if p.kind == "ASK" else pairs.Pair(p.ctx, p.src, p.kind, p.line, unit(p.unit), p.text)
            except Refused as e: bad[str(e)[:90]] += 1; continue
            y = list(pairs.print_pair(q))
            done += 1; touched += x != y; grown += len(y) - len(x); longest = max(longest, len(y)); f.write(struct.pack(f"<I{len(y)}H", len(y), *y))
    print(f"{Path(a[1]).name}: {done} rows written, {touched} changed, {sum(bad.values())} refused, {grown} tokens more, longest row {longest} tokens, {time.time() - t0:.0f} s; used: {dict(used.most_common())}")
    for k, n in bad.most_common(5): print("refused", n, k)
    return 1 if bad else 0


if __name__ == "__main__":
    a = sys.argv[1:]
    if len(a) >= 3 and a[0] == "table": table(a[1:])
    elif len(a) == 3: sys.exit(convert(a))
    else: sys.exit(__doc__)
