#!/usr/bin/env python3
"""Neno 0.2, target macos-arm64 (Apple silicon): the same 154 groups as groups.py; only the groups that call the system differ. macOS arm64 system calls: number in x16, `svc #0x80`, arguments x0..x5,
the answer in x0, an error is the CARRY flag set with the (positive) errno in x0 (Linux: a negative number in x0, number in x8, `svc #0`). The groups here turn the error into the Linux form (-errno), so the Neno
source and every phrase above them read the same answer on both. Differing groups: log_pop, stop_with, fail_with, stop_with_status, sys_end_as (and the call number in the data word of sys_begin: link.py CALLS).
groups.py is frozen and only read: its group table is copied, five entries are replaced, and everything is assembled again with the same code (the bytes of the other groups are identical).
Usage: groups_mac.py table | selftest"""
import sys, copy
from pathlib import Path
sys.path[:0] = [str(Path(__file__).resolve().parent)]
import groups as A

TARGET = "macos-arm64"
ENC, MASK, ROLES, PHRASE_OPS, PAIR_END, HOLD_BACK, FRAME_OPS, ENDS_OPS, UNRESOLVED, KIND = A.ENC, A.MASK, A.ROLES, A.PHRASE_OPS, A.PAIR_END, A.HOLD_BACK, A.FRAME_OPS, A.ENDS_OPS, A.UNRESOLVED, A.KIND
POP, COLD, SLOT, PUSH = A.POP, A.COLD, A.SLOT, A.PUSH
_saved = dict(A.GROUPS)
A.GROUPS.clear(); A.GROUPS.update({k: (t, copy.deepcopy(w), l) for k, (t, w, l) in _saved.items()})
SVC = "svc #0x80"
def put(name, words, code, loop=None):
    A.mk(name, words, code, loop)
W = A.W
A.mk("log_pop", [W("c", "cold")], A.LOGHEAD + f"""
 mov x0, #1
 mov x16, #4
 {SVC}
 mov w9, #10
 strb w9, [sp, #-16]!
 mov x1, sp
 mov x2, #1
 mov x0, #1
 mov x16, #4
 {SVC}
 add sp, sp, #16""")
STOP = f"cmp x0, #2\n b.ne @trap\n ldr x2, [x1], #8\n mov x0, #2\n mov x16, #4\n {SVC}"
A.mk("stop_with", [], f"{POP()}\n {STOP}\n mov x0, #1\n mov x16, #1\n {SVC}")
A.mk("fail_with", [], f"{POP()}\n {STOP}\n mov w0, #1\n mov x16, #1\n {SVC}")
A.mk("stop_with_status", [], f"""{POP('x4', 'x5')}
 {POP()}
 {STOP}
 mov x0, #1
 cmp x4, #1
 b.ne @e
 sub x6, x5, #1
 cmp x6, #254
 csel x0, x5, x0, ls
@e: mov x16, #1
 {SVC}""")
SYS = "ldr x16, [x21]\n" + "".join(f" ldp x10, x11, [x21, #{16 + 16 * j}]\n cmp x10, #2\n add x12, x11, #8\n csel x{j}, x12, x11, eq\n" for j in range(6))
A.mk("sys_end_as", [W("s", "slot", 0)], SYS + f""" {SVC}
 b.cc @ok
 sub x0, xzr, x0
@ok: mov x20, x21
 mov x1, x0
 mov x0, #1
 {SLOT('s')}
 stp x0, x1, [x9]""")
for _k, (_t, _w, _l) in list(A.GROUPS.items()):           # opening more memory: mprotect is call 74, an error sets the carry flag
    _a = "mov w8, #226\nsvc #0\ncbnz x0, "
    if _a in _t: A.GROUPS[_k] = (_t.replace(_a, f"mov x16, #74\n{SVC}\nb.cs "), _w, _l)
PIECES = [(t, loop) for t, _, loop in A.GROUPS.values()]
BUILT = A.assemble()
BYTES = {n: v[0] for n, v in BUILT.items()}
A.GROUPS.clear(); A.GROUPS.update(_saved)
BUILT_ARM = A.BUILT
match, selftest = A.match, None
def selftest():
    import itertools
    ops = [n for n in BUILT if n not in ("goto", "end_of_body") and not n.endswith("@test")]
    bad = [(a, b) for a, b in itertools.permutations(ops, 2) if A.match(BUILT[a][0], BUILT[a][1], BUILT[b][0], BUILT[b][1])]
    print("selftest: groups", len(ops), "pairs where one group can begin another:", bad[:10] or "none")
    return 1 if bad else 0
if __name__ == "__main__":
    if sys.argv[1:2] == ["selftest"]: sys.exit(selftest())
    diff = [n for n in BUILT if BUILT[n][0] != BUILT_ARM[n][0]]
    print("groups that differ from linux-arm64:", diff, "of", len(BUILT))
