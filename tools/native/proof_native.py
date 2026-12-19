#!/usr/bin/env python3
"""Proof of the native data check against the clang check, on the same blocks (training tool, never ships).
  proof_native.py gen show|chain|table N SEED OUT.json     make N blocks (show: gen_lang02 cases; chain: route blocks with 4 to 6 way chains) and write them down
  proof_native.py run show|chain|table IN.json OUT.json    check them with the path chosen by NENO_CHECK (unset = clang + C runtime, native = this folder's check_native.py), write the kept indexes and the time
  proof_native.py diff A.json B.json                 kept by A and dropped by B, and the reverse
The oracles are the generators' own (gen_lang02 expect, harness.derive_cases); only the way the program is built and run changes."""
import json, os, random, sys, tempfile, time
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tools" / d) for d in ("gen", "refc", "grammar", "assemble", "format", "validate", "harness", "native")]


def gen(kind, n, seed, out):
    import gen_m2 as GM
    p = GM.sets_for(1, 1)["train"][1]
    rng = random.Random(f"proof:{kind}:{seed}")
    items = []
    if kind == "show":
        import gen_lang02 as G
        fns = [G.while_block, G.memory_block, G.wide_block]
        seen = set()
        import refc
        while len(items) < n:
            c = fns[len(items) % 3](rng, p)
            if c["text"] in seen: continue
            try: refc.compile_source(c["text"] + "\n")
            except Exception: continue
            seen.add(c["text"]); items.append({k: c[k] for k in ("check", "expect") if k in c} | ({"table": c["table"]} if c.get("table") else {}))
    elif kind == "table":
        tabs, seen = [], set()
        while len(tabs) < n:
            need = rng.choice([(), ("number",), ("flag",), ("time",), ("unique",), ("number_default",), ("text_default", "flag_true")])
            t_, kinds, decl = GM.m5_decl(rng, p, need, n_fields=rng.choice([8, 9, 10]))
            if decl in seen or t_ in [t for t, _, _ in tabs]: continue
            seen.add(decl); tabs.append([t_, decl, kinds])
        items = tabs
    else:
        import refc, validate
        GM.CHAIN_LENGTHS[:] = [4, 5, 6]
        seen = set()
        while len(items) < n:
            kind_, text, shape = GM.m5_block(rng, p)
            if not (shape and len(shape) == 3 and shape[2] == "conds") or text in seen: continue
            seen.add(text)
            try: bl = refc.compile_source(text)
            except Exception: continue
            if any(validate.validate(b.unit, top=True) for b in bl): continue
            items.append(text)
    Path(out).write_text(json.dumps(items))
    print(kind, len(items), "blocks ->", out)


def run(kind, inp, out):
    items = json.loads(Path(inp).read_text())
    t = time.time()
    if kind == "show":
        import gen_lang02 as G
        tmp = tempfile.mkdtemp(prefix="proof-show-")
        good = set()
        for i in range(0, len(items), 60):
            part = items[i:i + 60]
            g = G.check_batch(part, tmp, f"b{i}")
            good |= {i + j for j in g}
    elif kind == "table":
        import chain_sample as CS
        good = set()
        for j in range(0, len(items), 5):      # 5 tables a program
            part = items[j:j + 5]
            bad, info = CS.run_table_batch(([tuple(x) for x in part], 21500 + 10 * (j // 5)))
            if bad is None:
                print("batch error:", info, flush=True); continue
            good |= {j + k for k, x in enumerate(part) if x[0] not in bad}
    else:
        import chain_sample as CS
        groups = CS.batches(items, 10)
        good = set()
        for j, g in enumerate(groups):
            bad, msg = CS.run_chain_batch(([items[i] for i in g], 21000 + 10 * (j % 8)))
            if bad is None:
                print("batch error:", msg, flush=True); continue
            good |= {i for k, i in enumerate(g) if k not in bad}
    el = time.time() - t
    Path(out).write_text(json.dumps({"mode": os.environ.get("NENO_CHECK", "clang"), "n": len(items), "kept": sorted(good), "seconds": el}))
    print(f"{kind}: {len(good)} of {len(items)} kept, {el:.1f} s, {len(items) / el:.2f} blocks/s ({os.environ.get('NENO_CHECK', 'clang')})")


def diff(a, b):
    A, B = (json.loads(Path(x).read_text()) for x in (a, b))
    ka, kb = set(A["kept"]), set(B["kept"])
    print(f"{A['mode']} kept {len(ka)}, {B['mode']} kept {len(kb)} of {A['n']}; kept by {A['mode']} only: {sorted(ka - kb)}; kept by {B['mode']} only: {sorted(kb - ka)}")


if __name__ == "__main__":
    c = sys.argv[1]
    if c == "gen": gen(sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5])
    elif c == "run": run(sys.argv[2], sys.argv[3], sys.argv[4])
    elif c == "diff": diff(sys.argv[2], sys.argv[3])
