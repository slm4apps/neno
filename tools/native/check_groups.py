#!/usr/bin/env python3
"""G2: the groups part of assets/native.txt written from the assembly text files (groups/TARGET/*.asm) by write_groups.neno, built by the model (stage 0) and run here.
  neno build tools/native/write_groups.neno -o /tmp/write_groups --plugins plugins     (any target that runs on this machine)
  check_groups.py /tmp/write_groups     runs it in tools/native and compares every line with the groups part of native.txt (up to the last W line); prints ops equal / total per target
tools/native/dump_groups.py makes the .asm files from groups.py, groups_mac.py and groups_x86.py (which stay the reference until G3)."""
import subprocess, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent
want = (HERE.parents[1] / "assets" / "native.txt").read_text().split("\n")
end = max(i for i, l in enumerate(want) if l.startswith("W ")) + 1
want = want[:end]
got = subprocess.run([sys.argv[1]], cwd=HERE, capture_output=True, text=True, timeout=600).stdout.split("\n")[:end]
def ops(lines):
    out, t = {}, None
    for l in lines:
        if l.startswith("T "): t = l[2:]; out[t] = {}
        elif l.startswith("G "): cur = out[t].setdefault(l.split()[1], [l])
        elif l.startswith("O ") or l.startswith("E "): cur.append(l)
    return out
g, w = ops(got), ops(want)
bad = 0
for t in w:
    eq = sum(1 for n in w[t] if g.get(t, {}).get(n) == w[t][n]); bad += len(w[t]) - eq
    print(f"{t}: {eq} of {len(w[t])} operations equal", [n for n in w[t] if g.get(t, {}).get(n) != w[t][n]][:5] or "")
print("whole groups part identical:", got == want)
sys.exit(0 if got == want and not bad else 1)
