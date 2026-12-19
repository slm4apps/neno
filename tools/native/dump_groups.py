#!/usr/bin/env python3
"""G2: dumps every instruction group of groups.py (linux-arm64), groups_mac.py (macos-arm64) and groups_x86.py (linux-x86) as assembly text,
one file per operation and target: tools/native/groups/<target>/<op>.asm, and tools/native/groups/<target>/index.txt (the operations in table order, then the `W` line).
A file: `; word NAME KIND STRING ENC` lines (the data word fields, in order: the word number i is the marker i in the text), an optional `; loop LABEL` line, then the text the assembler takes.
The Python groups stay the reference until G3 (they are read by this script, by gen_native.py, link.py, asmneno.py and the tests under tools/native). Usage: dump_groups.py"""
import sys, shutil
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE)] + [str(HERE.parent / d) for d in ("assemble", "format", "grammar", "validate")]
import groups, link
mac_groups = {}
_real = groups.assemble
def _capture():
    mac_groups.update(groups.GROUPS)
    return _real()
groups.assemble = _capture
import groups_mac
groups.assemble = _real
import groups_x86

def dump(target, table, enc, bytes_of):
    d = HERE / "groups" / target
    shutil.rmtree(d, ignore_errors=True); d.mkdir(parents=True)
    names = list(bytes_of)
    assert list(table) == names, target
    for n, (text, words, loop) in table.items():
        head = [f"; word {w} {kind} {-1 if si is None else si} {enc[kind]}" for w, kind, si in words]
        if loop: head.append(f"; loop {loop}")
        (d / f"{n}.asm").write_text("\n".join(head + [text]) + "\n")
    (d / "index.txt").write_text("\n".join(names + ["W " + " ".join(sorted(link.WRITES))]) + "\n")
    print(target, len(names), "groups")

dump("linux-arm64", groups.GROUPS, groups.ENC, groups.BUILT)
dump("macos-arm64", mac_groups, groups.ENC, groups_mac.BUILT)
dump("linux-x86", groups_x86.GROUPS, groups_x86.ENC, groups_x86.BUILT)
