#!/usr/bin/env python3
"""Static program file (ELF) for a linked Neno program, linux-x86 or linux-arm64 (training tool, never ships). It places bytes and fills header and data fields; the only instructions it lays are the
START STUB below (decision for the owner), everything else is the linked blob of link.py plus ONE copy of the existing group make_stack_for (its landing pad is the entry path).
Start state without hand-written code: the kernel gives a process an empty register set, so the registers the groups need (value stack, frame, memory top and end, flag, chain join, free frame area)
are restored by the landing pad of make_stack_for, which loads them from a fake saved-register frame; the frame is DATA (written here, absolute addresses, fixed load address, no relocation) and then
the pad calls the program's first phrase. The stub only points the machine stack at that frame and jumps to the pad:
  linux-x86 : lea rsp, [rip+frame] ; jmp pad                 (the rest of the stub: environment, reserve, trap handler, see tools/native/stub)
  linux-arm64: adrp x9, frame ; mov sp, x9 ; b pad
Memory (zeroed, by segments): machine stack 8 MB, value stack 4 MB, frames 64 MB, memory 128 MB. The program takes NENO_PORT, NENO_HOST (default 0.0.0.0), NENO_DB (the store file, default store.log) and
NENO_FILES from its environment, as the 0.1 servers do (tools/native/runloop.neno).
Usage: elfwrite.py TARGET (example.neno | progs-name) OUT [--files FOLDER]   (builds with serve_test.build)"""
import re, struct, sys, tempfile
from pathlib import Path
HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE)]
import link

BASE, STK, STKSZ, VS, VSSZ, FR, FRSZ, MEM, MEMSZ = 0x400000, 0x10000000, 0x800000, 0x20000000, 0x400000, 0x21000000, 0x4000000, 0x30000000, 0
PAGE = 0x4000
PHSZ = 56
# The start stub (tools/native/stub: make.py assembles the .s files into stubs.py; not model output). It reads NENO_MAX_MEMORY from the environment, reserves a range without access (mmap, private + anonymous +
# noreserve; the size of the variable, rounded up to whole MiB, or 16 TiB / 1 TB; refused: 1/8 less, again, down to 1 MB), puts its start into the two memory registers of the start frame and its end into frame page + 0x110,
# points the stack at the start frame, installs the SIGTRAP handler (the one error exit of every group ends in it: it writes one line to standard error, exit 72 when the range is used up, 73 for a buffer, list or reply
# that is full) and jumps to the landing pad. The program opens what it needs in steps (groups.py, groups_x86.py). No memory size is fixed in the file.
sys.path[:0] = [str(HERE / "stub")]
import stubs
RESERVE = stubs.STUB          # the whole stub per target (the name is kept for machwrite.py and the tests)
STUB = {t: (len(b) + 15) // 16 * 16 for t, b in stubs.STUB.items()}          # the room of the stub in the code, per target
CODE_OFF = 0x1000          # the blob starts on a page (the arm64 linker's adrp / add pairs count from the page of the blob)
EM = {"linux-x86": 62, "linux-arm64": 183}


def arm_stub(stub, frame_off, pad_off):
    """patch the arm64 stub: word 0 is adrp x9, frame (frame_off: bytes from the page of the stub to the frame); the only `b 0` is the jump to the landing pad (pad_off: bytes from the stub start to the pad)"""
    stub = bytearray(stub)
    j = next(i for i in range(0, len(stub), 4) if stub[i:i + 4] == b"\0\0\0\x14")
    page, jump = frame_off >> 12, (pad_off - j) >> 2
    if frame_off & 0xFFF or pad_off & 3 or not -(1 << 20) <= page < 1 << 20 or not -(1 << 25) <= jump < 1 << 25: raise SystemExit("start stub: distance out of reach")
    stub[0:4] = struct.pack("<I", 0x90000009 | (page & 3) << 29 | (page >> 2 & 0x7FFFF) << 5)
    stub[j:j + 4] = struct.pack("<I", 0x14000000 | jump & 0x3FFFFFF)
    return bytes(stub)


def x86_stub(stub, frame_va, stub_va, pad_off):
    """patch the x86 stub: lea rsp, [rip+d1] at byte 3 (the frame), the only e9 00000000 (after mov [rsp-8], rax) is jmp pad (pad_off: bytes from the stub start to the pad)"""
    stub = bytearray(stub)
    j = stub.index(bytes.fromhex("48894424f8e900000000")) + 5
    stub[6:10] = struct.pack("<i", frame_va - (stub_va + 10))
    stub[j + 1:j + 5] = struct.pack("<i", pad_off - (j + 5))
    return bytes(stub)


def make(target, L, blob):
    """the bytes of the program file"""
    g = link.groups
    mfs, offs, _ = g.BUILT["make_stack_for"]
    mfs = bytearray(mfs)
    if target == "linux-x86": sig = bytes.fromhex("488b0424488b5c2408"); asize = 88
    else: sig = bytes.fromhex("f35340a9"); asize = 112          # ldp x19, x20, [sp]
    # the pad is the LAST occurrence of its first instructions (the group itself saves, never loads, in that order)
    pad = bytes(mfs).rindex(sig)
    main = L.phr.get("\0main", L.phr.get("\0start"))
    code = bytearray(blob)
    code += b"\0" * (-len(code) % 16)
    mfs_at = len(code); code += mfs
    lk = link.Linker(); lk.code = code
    for p, kind, si, enc in offs:
        if kind == "phrb": lk.patch_rel(mfs_at + p, enc, main)
    code = lk.code
    code += b"\0" * (-len(code) % 16)
    stub_at = len(code); code += bytes(STUB[target])          # the start stub is the LAST bytes of the code (the entry point), after the blob
    nph = 5
    code_va = BASE + CODE_OFF
    frame_va = STK + STKSZ                               # the fake saved frame is the first bytes of the page above the machine stack
    rec_va = frame_va + 0x100                             # the record of the "stack" the program runs on: [0] the saved stack pointer, [8] 0 (nothing to go back to)
    if target == "linux-x86":
        frame = struct.pack("<11Q", rec_va, MEM + MEMSZ, 1, 0, FR, 0, MEM, 0, FR, VS, 0)          # record, rbx, rbp, r8, r9, r10, r12, r13, r14, r15, continue
        stub = x86_stub(RESERVE[target], frame_va, code_va + stub_at, (mfs_at + pad) - stub_at)          # the two distances are measured by the file layout
    else:
        frame = struct.pack("<14Q", rec_va, FR, 0, 1, 0, MEM + MEMSZ, MEM, 0, VS, FR, 0, 0, 0, 0)  # record x19, x20, x21, x22, x23, x24, x25, x26, x27, x28, x29, x30, continue
        stub = arm_stub(RESERVE[target], frame_va - ((code_va + stub_at) & ~0xFFF), (mfs_at + pad) - stub_at)
    code[stub_at:stub_at + len(stub)] = stub
    entry = code_va + stub_at
    file = bytearray()
    ehdr = b"\x7fELF" + bytes([2, 1, 1, 0]) + bytes(8) + struct.pack("<HHIQQQIHHHHHH", 2, EM[target], 1, entry, 64, 0, 0, 64, PHSZ, nph, 0, 0, 0)
    code_end = CODE_OFF + len(code)
    data_off = (code_end + PAGE - 1) // PAGE * PAGE
    ph = lambda fl, off, va, fsz, msz: struct.pack("<IIQQQQQQ", 1, fl, off, va, va, fsz, msz, PAGE)
    pad_data = frame + bytes(0x100 - len(frame)) + struct.pack("<QQ", 0, 0)
    phs = ph(5, 0, BASE, code_end, code_end) + ph(6, data_off, STK, 0, STKSZ) + ph(6, data_off, frame_va, len(pad_data), PAGE) + ph(6, data_off, VS, 0, VSSZ) + ph(6, data_off, FR, 0, FRSZ)
    file += ehdr + phs
    file += bytes(CODE_OFF - len(file)) + code
    file += bytes(data_off - len(file)) + pad_data
    return bytes(file)


def ends(src):
    """a program that answers no requests ends after its last line: one more Neno line asks the system to end it with status 0 (without it the program runs past its end and crashes)"""
    if re.search(r"^when (?!the program starts)", src, re.M): return src
    line = "ask the system for call 94 with 0 as ended\n"
    m = re.search(r"^when the program starts[^\n]*\n(?:[ \t]+[^\n]*\n|[ \t]*\n|#[^\n]*\n)*", src.rstrip() + "\n", re.M)
    if not m: return src.rstrip() + "\n" + line
    return src[:m.start()] + m[0].rstrip() + "\n  " + line + src[m.end():]


def main():
    argv = sys.argv[1:]
    if len(argv) < 3: sys.exit(__doc__)
    target, what, out = argv[0], argv[1], argv[2]
    link.set_target(target)
    import serve_test
    serve_test.STAGE = list(dict.fromkeys(list(serve_test.STAGE) + ["terminal", "assembler", "lint", "progfile", "linker", "reader"]))
    src = Path(what).read_text() if Path(what).exists() else (HERE / "progs" / f"{what}.neno").read_text()
    L, blob = serve_test.build(ends(src), tempfile.mkdtemp(prefix="elf-"))
    elf = make(target, L, blob)
    Path(out).write_bytes(elf)
    print(f"{out}: {len(elf)} bytes (code {len(blob)} + group {len(link.groups.BUILT['make_stack_for'][0])} + stub {STUB[target]}; target {target})")


if __name__ == "__main__":
    main()
