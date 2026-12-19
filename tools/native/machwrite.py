#!/usr/bin/env python3
"""Program file for macOS on Apple silicon (Mach-O) for a linked Neno program (training tool, as elfwrite.py, which makes the Linux files).
The blob of link.py, one copy of make_stack_for and the 3 instruction start stub are the same as on Linux arm64. What differs is the file:
 - the Mac loads a program at a shifted address, so the pointers in the start frame are listed for the loader (rebase list), which adds the shift;
 - the program must name the system loader and library, although no library routine is called;
 - the file must be signed: `codesign -s -` (a signature without a name, made on this Mac).
A plugin NAME may have a file NAME.macos.neno beside it: its phrases replace the phrases of the same name (other system calls, other layouts).
Usage: machwrite.py PROGRAM.neno OUT"""
import re, struct, subprocess, sys, tempfile
from pathlib import Path
sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent; ROOT = HERE.parents[1]
sys.path[:0] = [str(HERE)] + [str(HERE.parent / d) for d in ("assemble", "refc", "format", "grammar", "validate")]
import link, elfwrite
PAGE, BASE = 0x4000, 0x100000000
STKSZ, VSSZ, FRSZ, MEMSZ = 0x800000, 0x400000, 0x4000000, 0          # MEMSZ 0: the memory is not in the file; the start stub reserves it


def phrases(text):
    """{name: text of the phrase with the comment lines right above it}"""
    out = {}; cur = None; note = []
    for l in text.split("\n"):
        m = re.match(r'define "([^"]+)"', l)
        if m: cur = m[1]; out[cur] = note + [l]; note = []
        elif l.startswith("#"): note.append(l); cur = None
        elif cur and (l.startswith(" ") or not l.strip()): out[cur].append(l)
        else: cur = None; note = []
    return {k: "\n".join(v).rstrip() + "\n" for k, v in out.items()}


def expand(text):
    """puts the plugins in, with the Mac form of the phrases that have one"""
    def plug(m):
        p = ROOT / "plugins02" / f"{m[1]}.neno"; t = p.read_text(); mac = p.with_suffix(".macos.neno")
        if mac.exists():
            base = phrases(t)
            for name, body in phrases(mac.read_text()).items():
                if name not in base: t += "\n" + body; continue
                assert t.count(base[name].rstrip()) == 1, name
                t = t.replace(base[name].rstrip(), body.rstrip())
        return t
    return re.sub(r"^use the ([a-z0-9_]+) plugin$", plug, text, flags=re.M)


def seg(name, va, vsz, off, fsz, prot): return struct.pack("<II16sQQQQIIII", 0x19, 72, name.encode(), va, vsz, off, fsz, prot, prot, 0, 0)
def up(n, a=PAGE): return (n + a - 1) // a * a


# in the start stub, after sp is set to the start frame: x6 = 1 TB (the call overwrites x1); again: mmap(0, x6, no access, private + anonymous + noreserve, -1, 0), call 197; refused: 1/8 less, again (under 1 MB: brk 71);
# then the start of the range goes to x24 and x25 of the start frame (nothing is open yet) and its end to the record of the main area (frame + 0x110). 1 TB is more than any Mac has; a larger range costs start time (measured 17 Dec: 64 TB 127 ms, 4 TB 9 ms, 1 TB 4 ms, 256 GB 2 ms).
RESERVE = struct.pack("<17I", 0xd2c02006, 0xaa0603e1, 0xd2800000, 0xd2800002, 0x52820843, 0x92800004, 0xd2800005, 0xd28018b0, 0xd4001001, 0x540000a3, 0xcb460cc6, 0xd354fcc1, 0xb5fffea1, 0xd42008e0, 0xa90283e0, 0x8b060001, 0xf9008be1)


def make(L, blob):
    g = link.groups; mfs, offs, _ = g.BUILT["make_stack_for"]; pad = bytes(mfs).rindex(bytes.fromhex("f35340a9"))
    main = L.phr.get("\0main", L.phr.get("\0start")); code = bytearray(blob); code += b"\0" * (-len(code) % 16); at = len(code); code += mfs
    lk = link.Linker(); lk.code = code
    for p, kind, si, enc in offs:
        if kind == "phrb": lk.patch_rel(at + p, enc, main)
    code = lk.code; code += b"\0" * (-len(code) % 16); stub = len(code); code += bytes(up(12 + len(RESERVE), 16))
    text = up(PAGE + len(code)); data = BASE + text                     # code begins one page into the file; then: start frame, stack, values, frames, memory
    # the fake saved frame is read from the machine stack: it stands at the start of the data page, above the machine stack, as in the Linux file
    stk, data_va = data, data + STKSZ; vs = data_va + PAGE; fr = vs + VSSZ; mem = fr + FRSZ; rec = data_va + 0x100
    frame = [rec, fr, 0, 1, 0, mem, mem, 0, vs, fr, 0, 0, 0, 0]
    code_va = BASE + PAGE; s = elfwrite.arm_stub(data_va - ((code_va + stub) & ~0xFFF), at + pad - stub - len(RESERVE)); code[stub:stub + 12 + len(RESERVE)] = s[:8] + RESERVE + s[8:]
    page = struct.pack("<14Q", *frame); page += bytes(PAGE - len(page))
    segs = [("__PAGEZERO", 0, BASE, 0, 0, 0), ("__TEXT", BASE, text, 0, text, 5), ("__STACK", stk, STKSZ, 0, 0, 3), ("__DATA", data_va, PAGE, text, PAGE, 3), ("__MEMORY", vs, VSSZ + FRSZ, 0, 0, 3)]
    reb = bytearray([0x11])                                              # rebase list: pointers; each at (segment 3, offset)
    for i, v in enumerate(frame):
        if v > BASE: reb += bytes([0x20 | 3, i * 8, 0x51])
    reb += b"\0"; reb += b"\0" * (-len(reb) % 8)
    link_off = text + PAGE; link_va = mem + MEMSZ; segs.append(("__LINKEDIT", link_va, PAGE, link_off, len(reb), 1))
    cmds = [seg(*s) for s in segs]
    cmds.append(struct.pack("<II10I", 0x80000022, 48, link_off, len(reb), 0, 0, 0, 0, 0, 0, 0, 0))
    cmds.append(struct.pack("<II4I", 0x2, 24, link_off + len(reb), 0, link_off + len(reb), 0))
    cmds.append(struct.pack("<II18I", 0xB, 80, *[0] * 18))
    cmds.append(struct.pack("<III", 0xE, 32, 12) + b"/usr/lib/dyld".ljust(20, b"\0"))
    cmds.append(struct.pack("<II16s", 0x1B, 24, b"neno program 0.2"))
    cmds.append(struct.pack("<IIIIII", 0x32, 24, 1, 11 << 16, 11 << 16, 0))
    cmds.append(struct.pack("<IIQQ", 0x80000028, 24, PAGE + stub, 0))
    lib = b"/usr/lib/libSystem.B.dylib\0"; n = up(24 + len(lib), 8); cmds.append(struct.pack("<IIIIII", 0xC, n, 24, 2, 1 << 16, 1 << 16) + lib.ljust(n - 24, b"\0"))
    body = b"".join(cmds); head = struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, 2, len(cmds), len(body), 0x200085, 0)
    f = bytearray(head + body); f += bytes(PAGE - len(f)); f += code; f += bytes(text - len(f)); f += page; f += reb
    return bytes(f)


def build(src, out):
    link.set_target("macos-arm64"); import serve_test
    serve_test.STAGE = list(dict.fromkeys(list(serve_test.STAGE) + ["terminal", "assembler", "lint"]))
    L, blob = serve_test.build(elfwrite.ends(expand(src)), tempfile.mkdtemp(prefix="mach-")); out = Path(out); tmp = out.with_name(out.name + ".new"); tmp.write_bytes(make(L, blob)); tmp.chmod(0o755)
    r = subprocess.run(["codesign", "-s", "-", "-f", "-i", "neno." + out.name, str(tmp)], capture_output=True, text=True)
    if r.returncode: raise SystemExit("codesign: " + r.stderr.strip())
    tmp.replace(out); return out.stat().st_size, len(blob)


if __name__ == "__main__":
    if len(sys.argv) != 3: sys.exit(__doc__)
    size, code = build(Path(sys.argv[1]).read_text(), sys.argv[2]); print(f"{sys.argv[2]}: {size:,} bytes, {code:,} of them the program")
