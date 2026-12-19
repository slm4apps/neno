#!/usr/bin/env python3
"""Run each `# case NAME` block of a model-gaps test file as its own program, so one wrongly read line does not hide the others.
Usage: split_probe.py FILE.test.neno NENO MODEL PLUGINS [WORKDIR]      prints one line per case: PASS, FAIL (wrong value) or NOBUILD (message).
A file with no `# case` line is run as one case. The header (everything before `when the program starts`) is shared by all cases."""
import re, subprocess, sys, tempfile
from pathlib import Path

src, neno, model, plugins = sys.argv[1:5]
work = Path(sys.argv[5] if len(sys.argv) > 5 else tempfile.mkdtemp(prefix="gap-"))
work.mkdir(parents=True, exist_ok=True)
text = Path(src).read_text()
head, _, body = text.partition("when the program starts\n")
cases, name = {}, "all"
for line in body.splitlines():
    m = re.match(r"\s+# case (\S+)", line)
    if m:
        name = m.group(1)
        cases.setdefault(name, [])
    elif not line.strip().startswith("do \"test.done\""):
        cases.setdefault(name, []).append(line)
for n, ls in cases.items():
    f = work / f"{n}.test.neno"
    f.write_text(head + "when the program starts\n" + "\n".join(ls) + "\n  do \"test.done\" as x\n")
    r = subprocess.run([neno, "test", str(f), "--model", model, "--plugins", plugins], capture_output=True, text=True, timeout=300)
    out = r.stdout + r.stderr
    msg = [l.strip() for l in out.splitlines() if l.strip() and not re.search(r"perl|LANG|LC_|locale|are supported", l)]
    if "0 failed" in out and "1 files, 1 passed" in out or re.search(r"ok\s+\S+: \d+ passed, 0 failed", out):
        print(f"PASS     {n}")
    else:
        key = [l for l in msg if (re.match(r"line \d+:", l) and ": ok" not in l) or "expected" in l.lower() or l.startswith("FAIL") or "got" in l.split(":")[0:1]]
        key = [re.sub(r"\(lowest confidence (\d+)%\).*\|", r"(\1%) |", l) for l in key]
        print(f"{'FAIL' if 'it was not built' not in out else 'NOBUILD':8} {n}: {' | '.join((key or msg)[:3])[:300]}")
