#!/usr/bin/env python3
"""Makes the whole-number model file that examples/engine02/engine.neno reads, from a model of the shell (.nmw, float32, see shell/src/engine.rs).
Weights are rounded to 14 bits after the point; a number that does not fit its place is an error, never cut. Layout: embedding, per layer n1 qkv o n2 gate up down
(norms 32 bit, the rest 16 bit), last norm, table of 2^-x, the cos and sin tables of 8,192 positions. The arithmetic is written in engine_spec.py (the reference).
Usage: engine_model.py MODEL.nmw OUT.bin      (needs numpy)"""
import struct, sys
import numpy as np
from engine_spec import load, rope_tab
BITS, CTX = 14, 16384


def whole(a, kind, what, scale=1 << BITS):
    v = np.round(np.asarray(a) * scale); lim = np.iinfo(kind)
    if v.size and (v.min() < lim.min or v.max() > lim.max): sys.exit(f"{what}: {v.min() / scale:.4f} to {v.max() / scale:.4f} does not fit {kind} with {BITS} bits after the point")
    return v.astype(kind).tobytes()


def model_bytes(path):
    m = load(path); b = bytearray(whole(m["emb"], "<i2", "embedding"))
    for n, l in enumerate(m["layers"]):
        for k in ("n1", "qkv", "o", "n2", "gate", "up", "down"): b += whole(l[k], "<i4" if k in ("n1", "n2") else "<i2", f"layer {n} {k}")
    b += whole(m["norm"], "<i4", "last norm") + whole(2.0 ** (-np.arange(1024) / 1024), "<u2", "table")
    for t in rope_tab(CTX, 1): b += whole(t, "<i2", "positions")
    return bytes(b)


def request(model, cases):
    """cases: (prefix tokens, most new tokens) -> the whole input of the engine"""
    out = model + struct.pack("<III", 0, 10, len(cases))
    for pre, most in cases: out += struct.pack("<II", len(pre), most) + np.array(pre, "<u2").tobytes()
    return out


if __name__ == "__main__":
    if len(sys.argv) != 3: sys.exit(__doc__)
    b = model_bytes(sys.argv[1]); open(sys.argv[2], "wb").write(b); print(f"{sys.argv[2]}: {len(b):,} bytes")
