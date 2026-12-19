"""The assembler step, done by Neno: plugins02/assembler.neno for ARM, plugins02/assembler_intel.neno for Intel/AMD. No clang, otool or nm.

seed-arm64.json holds the bytes of every piece, found by the sha256 of its assembly text, and the pieces the assemblers themselves are
built from (both run on ARM). seed-x86.json holds the bytes of the Intel/AMD pieces. A text that is in the seed is looked up. A new text is assembled by assembler, built from the seed's own pieces.

  asmneno.py check     assemble every text of the seed again with Neno and compare
  asmneno.py update    assemble the texts that are new, and make today's pieces the seed
"""
import hashlib, json, os, struct, subprocess, sys
from pathlib import Path
sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
SEED = HERE / "seed-arm64.json"
SEED_X86 = HERE / "seed-x86.json"
_seed = {}


def seed(arch="arm64"):
    f = SEED if arch == "arm64" else SEED_X86
    if arch not in _seed: _seed[arch] = json.loads(f.read_text()) if f.exists() else {"code": {}}
    return _seed[arch]


def key(text, loop): return hashlib.sha256((text + "\0" + (loop or "")).encode()).hexdigest()


def code(pieces, arch="arm64"):
    """[(text, loop label or None)] -> [(bytes, place of the loop label or None)]"""
    known = seed(arch)["code"]
    new = [p for p in dict.fromkeys(pieces) if key(*p) not in known]
    if new and os.environ.get("NENO_SEED_PIECES"): raise SystemExit("the seed lacks a piece the assembler itself needs:\n" + new[0][0][:200])
    if new: known.update(zip([key(*p) for p in new], by_neno(new, arch)))
    return [(bytes.fromhex(known[key(*p)][0]), known[key(*p)][1]) for p in pieces]


def by_neno(pieces, arch="arm64"):
    r = subprocess.run([sys.executable, "-I", __file__, "run", arch], input=json.dumps(pieces), capture_output=True, text=True, env={**os.environ, "NENO_SEED_PIECES": "1"})
    if r.returncode: raise SystemExit("assembler in Neno: " + (r.stderr or r.stdout)[-2500:])
    return json.loads(r.stdout.splitlines()[-1])


def _run(pieces, arch):
    """In its own process: groups.py uses the seed's pieces here, so the assembler never depends on the pieces it is assembling."""
    import shutil, tempfile
    sys.path[:0] = [str(HERE)] + [str(HERE.parent / d) for d in ("assemble", "refc", "format", "grammar", "validate")]
    import link, refc
    esc = lambda t: t.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    d = Path(tempfile.mkdtemp(prefix="neno-asm-"))
    try:
        (d / "plugins").mkdir()
        name, call, jump = ("assembler", "asm.hex", "b ") if arch == "arm64" else ("assembler_intel", "ix.hex", "jmp ")
        link.stage(name, d / "plugins")
        # the place of the loop label is read from one extra branch to it, put after the last instruction
        texts = [x for t, loop in pieces for x in ((t, t + "\n" + jump + loop) if loop else (t,))]
        src = f"use the {name} plugin\n\nwhen the program starts\n" + "".join(
            f'  do "{call}" with "{esc(x)}" as r{i}\n  log the r{i}\n' for i, x in enumerate(texts))
        (d / "test.neno").write_text(src)
        blocks = refc.compile_source(src, path=d / "test.neno") + refc.compile_source((HERE / "values.neno").read_text())
        have = {b.unit.strings[0] for b in blocks if b.unit.ops[0] == "d_define"}
        blocks += [b for b in refc.compile_source((HERE.parent.parent / "plugins02" / "bytes.neno").read_text()) if b.unit.strings[0] not in have]
        kind = lambda b: {"d_define": 0, "d_start": 2}.get(b.unit.ops[0], 1)
        L, blob = link.link(sorted(blocks, key=kind))
        text, how = link.run_native(link.load_native(blob), L.phr.get("\0main", L.phr.get("\0start")))
    finally:
        shutil.rmtree(d, ignore_errors=True)
    out = text.splitlines(); res = []
    if how != "finished" or len(out) != len(texts): raise SystemExit(f"{how}, {len(out)} answers for {len(texts)} texts")
    bad = [f"{hx}\nin:\n{x}" for x, hx in zip(texts, out) if hx.startswith("ERROR")]
    if bad: raise SystemExit(bad[0])
    out = iter(out)
    for t, loop in pieces:
        hx = next(out); at = None
        if loop:
            long = bytes.fromhex(next(out)); tail = long[len(hx) // 2:]
            if long.hex()[:len(hx)] != hx: raise SystemExit("the extra branch changed the piece:\n" + t)
            if arch == "arm64": off = struct.unpack("<I", tail)[0] & 0x3FFFFFF; at = len(hx) // 2 + 4 * (off - (1 << 26) if off >> 25 else off)
            else: at = len(long) + int.from_bytes(tail[1:], "little", signed=True)
        res.append([hx, at])
    return res


def pieces_of_today():
    sys.path[:0] = [str(HERE)] + [str(HERE.parent / d) for d in ("assemble", "refc", "format", "grammar", "validate")]
    import groups, groups_mac, link
    arm = {n: [t, w, loop] for n, (t, w, loop) in groups.GROUPS.items()}
    return arm, list(dict.fromkeys([(g[0], g[2]) for g in arm.values()] + groups_mac.PIECES + [(link.SHIM, None)]))


def pieces_x86():
    import groups_x86
    return list(dict.fromkeys((t, loop) for t, _, loop in groups_x86.GROUPS.values()))


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "run": print(json.dumps(_run([tuple(p) for p in json.load(sys.stdin)], sys.argv[2])))
    elif cmd in ("check", "update"):
        arm, ps = pieces_of_today(); fail = 0
        for arch, ps in (("arm64", ps), ("x86", pieces_x86())):
            if cmd == "check":
                got = by_neno(ps, arch); want = [seed(arch)["code"].get(key(*p)) for p in ps]
                bad = [p[0][:60] for p, a, b in zip(ps, got, want) if a != b]; fail += len(bad)
                print(f"{arch}: assembled by Neno and equal to the seed: {len(ps) - len(bad)} of {len(ps)}, {sum(len(a[0]) // 2 for a in got)} bytes", bad[:3] or "")
            else:
                d = {"code": {key(*p): [b.hex(), at] for p, (b, at) in zip(ps, code(ps, arch))}}
                if arch == "arm64": d = {"pieces": arm, **d}
                (SEED if arch == "arm64" else SEED_X86).write_text(json.dumps(d, indent=0) + "\n"); print(arch, len(ps), "pieces in the seed")
        sys.exit(bool(fail))
    else: sys.exit(__doc__)
