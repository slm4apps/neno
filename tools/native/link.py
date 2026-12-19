#!/usr/bin/env python3
"""Links the Units of the reference compiler (tools/refc/refc.py) with the fixed groups of groups.py: every op is its group, the data words are filled from the unit's
string list in order of appearance (and from the unit's structure for block distances, frame sizes, hidden slots), child units are laid inline.
Test use (Mac, arm64): link.py test [name ...]   builds each plugins test (bytes crypto json text login by default) as a dylib, runs it
natively and compares the log lines with plugins/NAME.expect. log_pop is the memory buffer test group there (the real group needs the Linux write call)."""
import time, ctypes, os, re, shutil, struct, subprocess, sys, tempfile
from pathlib import Path
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path[:0] = [str(ROOT / "tools" / d) for d in ("native", "assemble", "refc", "format", "grammar", "validate")]
import abi, groups, refc
TARGET = "linux-arm64"
def set_target(t):
    """linux-arm64 (default: groups.py, unchanged), linux-x86 (groups_x86.py); macos-arm64 is groups_mac.py when it exists"""
    global groups, TARGET
    import importlib
    mod = {"linux-arm64": "groups", "linux-x86": "groups_x86", "macos-arm64": "groups_mac"}.get(t)
    if mod is None: raise SystemExit(f"unknown target {t}")
    groups = importlib.import_module(mod); TARGET = t
def arg_target(argv):
    """removes --target T from argv and selects it"""
    if "--target" in argv:
        i = argv.index("--target"); set_target(argv[i + 1]); del argv[i:i + 2]

COLD = {"d_remember": "global value", "for_each": "row after", "v_length": "text of number", "v_byte_at": "byte slow", "copy_bytes": "text of number", "log_pop": "text of number", "c_equal": "cold equal", "c_not_equal": "cold equal", "c_more": "cold more", "c_less": "cold less",
        "c_at_least": "cold at least", "c_at_most": "cold at most", "plus_as": "cold plus", "minus_as": "cold minus", "times_as": "cold times",
        "divided_by_as": "cold divided by", "remainder_as": "cold remainder", "and_bits_as": "cold and bits", "or_bits_as": "cold or bits",
        "xor_bits_as": "cold xor bits", "shl_as": "cold shifted left", "shr_as": "cold shifted right"}
def unesc(b):
    """escapes in source texts, as the C runtime reads them: \\" \\\\ \\n \\t; any other backslash stays"""
    out = bytearray(); i = 0
    while i < len(b):
        if b[i] == 92 and i + 1 < len(b) and b[i + 1] in b'"\\nt':
            out.append({34: 34, 92: 92, 110: 10, 116: 9}[b[i + 1]]); i += 2
        else:
            out.append(b[i]); i += 1
    return bytes(out)


# The system calls the Neno sources use (plugins/*.neno, tools/native/*.neno), by name: the call number of each target. The source writes the Linux arm64 number today; for another target the linker
# puts that target's number in the data word of the call (a data word only, the group is the same). A source that writes the NAME instead (`ask the system for call "openat" with ...`) needs no table of numbers
# in the source at all. macOS (no accept4, no ppoll, no clock_gettime, no getrandom call of this number set): see CALLS_MAC_NOTES.
CALLS = {"dup": (23, 32, 41), "unlinkat": (35, 263, 472), "renameat": (38, 264, 465), "openat": (56, 257, 463), "close": (57, 3, 6), "read": (63, 0, 3), "write": (64, 1, 4), "ppoll": (73, 271, None),
         "fsync": (82, 74, 95), "clock_gettime": (113, 228, None), "socket": (198, 41, 97), "bind": (200, 49, 104), "listen": (201, 50, 106), "getsockname": (204, 51, 32), "recvfrom": (207, 45, 29),
         "setsockopt": (208, 54, 105), "accept4": (242, 288, 30), "getrandom": (278, 318, 500), "exit_group": (94, 231, 1),
         "ioctl": (29, 16, 54), "nanosleep": (101, 35, None),
         "getpid": (172, 39, 20), "clone": (220, 56, 2), "execve": (221, 59, 59), "wait4": (260, 61, 7), "kill": (129, 62, 37), "pipe2": (59, 293, 42), "dup2": (24, 33, 90), "mmap": (222, 9, 197), "munmap": (215, 11, 73), "pselect6": (72, 270, 93), "sysctl": (202, 202, 202), "getdents64": (61, 217, 344), "newfstatat": (79, 262, 470), "readlinkat": (78, 267, 473), "mkdirat": (34, 258, 475), "symlinkat": (36, 266, 474), "fcntl": (25, 72, 92), "setpgid": (154, 109, 82), "gettimeofday": (169, 96, 116), "connect": (203, 42, 98), "chdir": (49, 80, 12)}
MAC_ONLY = {93: "select", 230: "poll", 500: "getentropy"}     # calls Linux arm64 has no equal for: a NAME.macos.neno file writes the Mac number itself
CALL_COL = {"linux-arm64": 0, "linux-x86": 1, "macos-arm64": 2}
def call_number(s):
    """the number of the call written in the source (a Linux arm64 number or a name) on the target"""
    col = CALL_COL[TARGET]
    if TARGET == "macos-arm64" and s.isdigit() and int(s) in MAC_ONLY: return int(s)
    row = CALLS.get(s) or next((r for r in CALLS.values() if str(r[0]) == s), None)
    if row is None:
        if s.isdigit() and col == 0: return int(s, 0)
        raise SystemExit(f"system call {s}: not in the call table (tools/native/link.py CALLS)")
    if row[col] is None: raise SystemExit(f"system call {s}: the target {TARGET} has no such call")
    return row[col]


TRAP = "\0trap"          # a stub that every unresolved phrase call points to (one brk)


class Frame:
    """slots of a phrase: parameters first, then the other names; the program level names have the same slots (after the parameters) in every frame"""
    def __init__(self, glob=None, gb=0):
        self.n = {}; self.count = 0; self.top = 0; self.glob = glob or {}; self.gb = gb; self.free = {}; self.hid_next = 0; self.hid_end = None; self.own = set()      # own: the inputs of the phrase, which win over a program level name
    def _alloc(self, k=1):
        i = self.count
        if self.glob and i < self.gb + len(self.glob) and i + k > self.gb: i = self.gb + len(self.glob)      # skip the range of the program level names
        self.count = i + k; self.top = max(self.top, self.count)
        return i
    def slot(self, name):
        if name in self.glob and name not in self.own: return (self.gb + self.glob[name]) * 16
        if name not in self.n: self.n[name] = self._alloc()
        return self.n[name] * 16
    def hidden(self, k=1):
        if self.free.get(k): return self.free[k].pop() * 16          # a block given back (a loop or a unit that has ended) is used again
        if self.hid_end is not None and self.hid_next + k <= self.hid_end:
            i = self.hid_next; self.hid_next += k; return i * 16
        return self._alloc(k) * 16
    def give(self, byte_offset, k=1):
        self.free.setdefault(k, []).append(byte_offset // 16)
    def size(self):
        return (max(self.top, self.gb + len(self.glob)) + 1) * 16


WRITES = {o for o in groups.ROLES if "S" in groups.ROLES[o]} | {o.name for o in abi.OPS if o.name.endswith("_as")} | {"remember_as", "make_buffer", "make_stack", "make_stack_for", "for_range", "for_each_in", "for_each", "take_over"}
RT = {"d_route": "\0handlers", "d_before_all": "\0handlers", "d_before_path": "\0handlers", "d_on_error": "\0handlers"}      # the program level slots the runtime lists live in
HANDLER_OPS = ("d_route", "d_before_all", "d_before_path", "d_on_error")
HIDDEN = {"for_range": 2, "for_each_in": 2, "for_each": 3}
# The linker lays no instruction word of its own: it fills the fields of the groups (and lays data words, texts, number words). The reply-ends-the-handler jump and remove_held are inside their groups (groups.py ENDS_OPS).
PAIRKEY = {"find_one_end": "find", "find_all_end": "find", "update_end": "upd", "add_to": "=new", "row_add": "=new"}      # "=NAME": the held name is fixed (the row just added is held as new)
PEND = {"find_one_begin": ("find", 0), "find_all_begin": ("find", 0), "update_begin": ("upd", 0)}
METHODS = {"GETs": "GET", "POSTs": "POST", "PUTs": "PUT", "PATCHes": "PATCH", "DELETEs": "DELETE"}
COLD2 = {"for_each": "row at"}


class Linker:
    def __init__(self, test=True, glob=None, gb=0):
        self.glob = glob or {}; self.gb = gb; self.pending = []; self.nh = 0; self.cur_handler = None
        self.code = bytearray(); self.fix = []; self.phr = {}; self.texts = {}; self.test = test; self.missing = set(); self.used = {}
        self.hl = []; self.ends = []; self.pend = {}; self.mark = 0; self.bg = []; self.arity = {}

    def patch(self, pos, enc, v):
        """put an absolute value into the field of the instruction at pos (relative fields are patched at the end)"""
        w = struct.unpack_from("<I", self.code, pos)[0]
        if enc == "imm12":
            if not 0 <= v < 4096: raise SystemExit(f"slot or offset {v}: more than 12 bits (a frame of more than 255 names is not supported)")
            w |= v << 10
        elif enc == "q12":
            if not 0 <= v < 4096: raise SystemExit(f"slot {v}: more than 4095")
            w |= v << 10
        elif enc in ("disp", "dispq", "imm32"):          # x86: a 32 bit field (the byte offset of a slot, the number of a slot times 16, an immediate)
            v = v * 16 if enc == "dispq" else v
            if not 0 <= v < 1 << 32: raise SystemExit(f"value {v}: more than 32 bits")
            self.code[pos:pos + 4] = struct.pack("<I", v); return
        elif enc in ("imm16", "lo16", "hi16"):
            if enc == "lo16": v &= 0xFFFF
            elif enc == "hi16": v >>= 16
            if not 0 <= v < 65536: raise SystemExit(f"value {v}: more than 16 bits")
            w |= v << 5
        else:
            raise SystemExit(f"enc {enc}")
        self.code[pos:pos + 4] = struct.pack("<I", w)

    def patch_rel(self, pos, enc, target):
        if enc == "rel32":          # x86: the distance from the end of the field (rip relative, call and jmp rel32); the field is the last 4 bytes of its instruction
            d = target - (pos + 4)
            if not -(1 << 31) <= d < (1 << 31): raise SystemExit(f"distance {d}: more than 2 GB")
            self.code[pos:pos + 4] = struct.pack("<i", d); return
        d = target - pos
        w = struct.unpack_from("<I", self.code, pos)[0]
        if enc == "adr":
            if not -(1 << 20) <= d < (1 << 20): raise SystemExit(f"adr distance {d}: more than 1 MB")
            w |= ((d & 3) << 29) | (((d >> 2) & 0x7FFFF) << 5)
        elif enc == "pg21":          # adrp: the distance in pages from the page of the instruction (the blob starts on a page), 4 GB
            pg = (target >> 12) - (pos >> 12)
            if not -(1 << 20) <= pg < (1 << 20): raise SystemExit(f"adrp distance {pg} pages: more than 4 GB")
            w |= ((pg & 3) << 29) | (((pg >> 2) & 0x7FFFF) << 5)
        elif enc == "lo12":          # the low 12 bits of the address of the target (the blob starts on a page)
            w |= (target & 0xFFF) << 10
        elif enc == "b26":
            assert d % 4 == 0
            if not -(1 << 27) <= d < (1 << 27): raise SystemExit(f"branch distance {d}: more than 128 MB")
            w |= (d >> 2) & 0x3FFFFFF
        else:
            raise SystemExit(f"enc {enc}")
        self.code[pos:pos + 4] = struct.pack("<I", w)

    def group(self, op, unit_strings, cursor, frame, extra=None):
        name = "log_pop@test" if (op == "log_pop" and self.test and "log_pop@test" in groups.BUILT) else op
        b, offs, loop = groups.BUILT[name]
        start = len(self.code); self.code += b
        self.used[op] = self.used.get(op, 0) + 1
        info = {"start": start, "loop": start + loop if loop is not None else None, "words": {}}
        for p, kind, si, enc in offs:
            pos = start + p
            info["words"].setdefault(kind, []).append((pos, enc))
            s = unit_strings[cursor + si].decode() if si is not None else None
            if kind == "text":
                self.fix.append(("text", pos, unesc(unit_strings[cursor + si]), enc))
            elif kind == "numd":        # a number literal of up to 64 bits: one word in the data of the phrase, the group loads it (negative numbers as two's complement)
                v = call_number(s) if op == "sys_begin" and (TARGET != "linux-arm64" or s in CALLS) else int(s, 0)
                if not -2 ** 63 <= v < 2 ** 64: raise SystemExit(f"number {s}: more than 64 bits")
                self.fix.append(("numd", pos, v & (2 ** 64 - 1), enc))
            elif kind == "slot":
                self.patch(pos, enc, frame.slot(s))
            elif kind == "slotq":
                self.patch(pos, enc, frame.slot(s) // 16)
            elif kind == "pslot":          # the end of a begin / end pair: the held name of the begin
                k = PAIRKEY[op]; self.patch(pos, enc, frame.slot(k[1:] if k[0] == "=" else self.pend[k]) // 16)
            elif kind == "cold":
                self.fix.append(("phrase", pos, COLD[op], enc))
            elif kind == "cold2":
                self.fix.append(("phrase", pos, COLD2[op], enc))
            elif kind in ("hnd", "hndlo"):
                self.fix.append(("phrase", pos, self.cur_handler, enc))
            elif kind == "rtd":
                self.patch(pos, enc, frame.slot("rt_done"))
            elif kind == "endj":
                self.ends.append(pos)
            elif kind == "rt":
                self.patch(pos, enc, frame.slot(RT[op]))
            elif kind == "gbase":
                self.patch(pos, enc, self.gb * 16)
            elif kind == "gcount":
                self.patch(pos, enc, len(self.glob) * 16)
            elif kind in ("phrase", "phlo", "phrb"):
                self.fix.append(("phrase", pos, s, enc))
            elif kind == "phr":
                self.fix.append(("phrase", pos, PHRASE_NAME.get(op, op), enc))
            elif kind in ("blk", "ifslot", "hid", "size"):
                pass
            else:
                raise SystemExit(f"word kind {kind}")
        return info

    def setv(self, info, kind, v):
        for pos, enc in info["words"][kind]: self.patch(pos, enc, v)

    def setrel(self, info, kind, target):
        for pos, enc in info["words"][kind]: self.fix.append(("rel", pos, target, enc))

    def body(self, unit, frame, top=False):
        """lay the ops of the unit (and its children) inline; returns nothing"""
        cur, kid, last_if = 0, 0, None
        for op in unit.ops:
            o = abi.OPS[abi.OP_INDEX[op]]
            if groups.KIND[op] == "unresolved":
                raise SystemExit(f"op {op} has no group: {groups.UNRESOLVED[op]}")
            if op == "repeat_while":
                cond, body = unit.children[kid], unit.children[kid + 1]; kid += 2
                top0 = len(self.code); self.body(cond, frame)
                g = self.group(op, unit.strings, cur, frame); self.body(body, frame)
                gt = self.group("goto", [], 0, frame); self.setrel(gt, "blk", top0)
                self.setrel(g, "blk", len(self.code))
            elif op in HANDLER_OPS:
                child = unit.children[kid]; kid += 1
                self.nh += 1; self.cur_handler = f"route handler {self.nh}"; self.pending.append((self.cur_handler, child))
                self.hl.append((op, self.nh, [s.decode() for s in unit.strings[cur:cur + o.nstr]]))
                self.group(op, unit.strings, cur, frame)
            elif op in ("for_range", "for_each_in", "for_each"):
                child = unit.children[kid]; kid += 1
                h = frame.hidden(HIDDEN[op])
                g = self.group(op, unit.strings, cur, frame); self.setv(g, "hid", h); self.body(child, frame)
                gt = self.group("goto", [], 0, frame); self.setrel(gt, "blk", g["loop"])
                self.setrel(g, "blk", len(self.code)); frame.give(h, HIDDEN[op])
            elif op in ("if_then", "otherwise_then"):
                child = unit.children[kid]; kid += 1
                if op == "if_then" and last_if is None: last_if = frame.hidden(1)      # one hidden slot per unit: an otherwise follows its if directly, and the child units have their own
                if last_if is None: raise SystemExit("otherwise without an if in the same unit")
                g = self.group(op, unit.strings, cur, frame); self.setv(g, "ifslot", last_if); self.body(child, frame)
                self.setrel(g, "blk", len(self.code))
            elif op in ("d_define", "d_start"):
                raise SystemExit("nested define")
            else:
                if op in PAIRKEY: self.pend.setdefault(PAIRKEY[op], None)
                if op == "bg_begin" and unit.strings[cur].decode() not in self.bg: self.bg.append(unit.strings[cur].decode())
                self.group(op, unit.strings, cur, frame)
                self.glue(op, [s.decode() for s in unit.strings[cur:cur + o.nstr]], frame)
            cur += o.nstr
            if o.nchild and op not in ("repeat_while", "for_range", "for_each_in", "for_each", "if_then", "otherwise_then") + HANDLER_OPS:
                raise SystemExit(f"op {op}: child unit not supported")
        if last_if is not None: frame.give(last_if)

    def glue(self, op, strs, frame):
        if op in PEND: self.pend[PEND[op][0]] = strs[PEND[op][1]]

    def color(self, unit, frame, nparams):
        """names that are never alive together share a slot (a frame of more than 255 names does not fit the 12 bit field). A name that may be read before it is written keeps its own slot."""
        occ, spans, t = {}, [], [0]
        def walk(u):
            cur, kid = 0, 0
            for op in u.ops:
                o = abi.OPS[abi.OP_INDEX[op]]; t[0] += 1; here = t[0]
                if op == "repeat_while":
                    cond, body = u.children[kid], u.children[kid + 1]; kid += 2
                    a0 = t[0]; walk(cond); here = t[0]
                    note(op, u, cur, here); walk(body); spans.append((a0, t[0]))
                elif o.nchild:
                    note(op, u, cur, here); child = u.children[kid]; kid += 1; walk(child)
                    if op in ("for_range", "for_each_in", "for_each"): spans.append((here, t[0]))
                else:
                    note(op, u, cur, here)
                cur += o.nstr
        def note(op, u, cur, tt):
            name = "log_pop@test" if op == "log_pop" and "log_pop@test" in groups.BUILT else op
            for p, kind, si, enc in groups.BUILT[name][1]:
                if kind in ("slot", "slotq"):
                    nm = u.strings[cur + si].decode()
                    if nm in self.glob: continue
                    e = occ.setdefault(nm, [tt, tt, op in WRITES, False])
                    e[1] = tt
                    if kind == "slot": e[3] = True                 # a byte offset field of 12 bits: only the first 255 slots can be named by it
                    if e[0] == tt and op not in WRITES: e[2] = False
        walk(unit)
        for nm, e in occ.items():
            if not e[2]: e[0] = 0                          # first seen as a read: alive from the start
        for _ in range(8):                                 # a name that occurs inside a loop is alive over the whole loop
            moved = False
            for a0, b0 in spans:
                for nm, e in occ.items():
                    if e[1] >= a0 and e[0] <= b0:
                        lo, hi = min(e[0], a0), max(e[1], b0)
                        if (lo, hi) != (e[0], e[1]): e[0], e[1] = lo, hi; moved = True
            if not moved: break
        import heapq
        order = sorted(occ.items(), key=lambda kv: kv[1][0])
        for want in (True, False):                          # the names that a 12 bit group writes first (low slots), then the others (a 16 bit scaled field reaches 4095 slots)
            free, busy = [], []
            for nm, (lo, hi, _, near) in order:
                if near != want or nm in frame.n: continue                     # a parameter
                while busy and busy[0][0] < lo: free.append(heapq.heappop(busy)[1])
                idx = free.pop(0) if free else frame._alloc()
                frame.n[nm] = idx; heapq.heappush(busy, (hi, idx))
            if want and frame.count + len(order) > 200 and frame.hid_end is None:      # a big frame: room for the hidden slots (loops, ifs) below 255 too
                frame.hid_next = frame.count; frame.count += 48; frame.top = max(frame.top, frame.count); frame.hid_end = frame.count

    def top(self, unit):
        ops = unit.ops
        if ops[0] not in ("d_define", "d_start"):
            raise SystemExit(f"top level op {ops[0]} is not linked here")
        frame = Frame(self.glob, self.gb); cur = 0; name = None
        for op in ops:                                   # parameter names first: they are the first slots (do_with puts the arguments there in order)
            o = abi.OPS[abi.OP_INDEX[op]]
            if op == "d_define" and name is None: name = unit.strings[cur].decode()
            if op == "d_param": frame.own.add(unit.strings[cur].decode()); frame.slot(unit.strings[cur].decode())
            cur += o.nstr
        self.color(unit.children[0], frame, 0)
        self.code += b"\0" * (-len(self.code) % 4)
        entry = len(self.code)
        if name is not None: self.phr[name] = entry; self.arity[name] = sum(op == "d_param" for op in ops)
        else: self.phr["\0start"] = entry
        cur = 0; zinfo = None
        for op in ops:
            o = abi.OPS[abi.OP_INDEX[op]]
            g = self.group(op, unit.strings, cur, frame)
            if "size" in g["words"]: zinfo = g
            cur += o.nstr
        self.body(unit.children[0], frame)
        eob = len(self.code); self.group("end_of_body", [], 0, frame)
        for pos in self.ends: self.patch_rel(pos, "rel32" if TARGET == "linux-x86" else "b26", eob)
        self.ends = []
        self.setv(zinfo, "size", frame.size())
        self.pool()
        if os.environ.get("NENO_FRAMES") and frame.size() > 3000: print("frame", name, frame.size() // 16, "slots", len(frame.n), "named")

    def pool(self):
        """the texts and number words the phrase just laid are put right after it (after its return, never run): the field that reaches them is 20 bits (1 MB), so they must be near their phrase, not at the end of the blob"""
        mine = [f for f in self.fix[self.mark:] if f[0] in ("text", "numd")]
        self.fix[self.mark:] = [f for f in self.fix[self.mark:] if f[0] not in ("text", "numd")]
        if mine:
            self.code += b"\0" * (-len(self.code) % 8)
            put = {}
            for kind, pos, what, enc in sorted(mine, key=lambda f: len(f[2]) if f[0] == "text" else 0):      # the big texts last: they are reached by their start only
                if (kind, what) not in put:
                    put[(kind, what)] = len(self.code)
                    self.code += struct.pack("<Q", len(what)) + what if kind == "text" else struct.pack("<Q", what)
                    self.code += b"\0" * (-len(self.code) % 8)
            for kind, pos, what, enc in mine:
                try: self.patch_rel(pos, enc, put[(kind, what)])
                except SystemExit as e: raise SystemExit(f"{e} (the phrase and its texts must be under 1 MB together)")
        self.mark = len(self.fix)

    def finish(self):
        back = {v: k for k, v in PHRASE_NAME.items()}      # a program that defines the op's own name (a plugin test) and not the wrapper phrase is called by the op's name
        self.fix = [(k, p, back[w] if k == "phrase" and w not in self.phr and back.get(w) in self.phr else w, e) for k, p, w, e in self.fix]
        self.code += b"\0" * (-len(self.code) % 8)
        stub = len(self.code)
        if self.test: self.code += (groups.BRK if TARGET == "linux-x86" else struct.pack("<I", 0xD4200000 | (70 << 5)))       # brk #70: only in the Mac test blob, so that a missing phrase is reported, not a crash; the program blob has none
        elif any(f[0] == "phrase" and f[2] not in self.phr for f in self.fix): raise SystemExit("unresolved phrase calls: " + ", ".join(sorted({f[2] for f in self.fix if f[0] == "phrase" and f[2] not in self.phr})))
        self.code += b"\0" * (-len(self.code) % 8)
        for kind, pos, what, enc in self.fix:
            if kind == "rel": self.patch_rel(pos, enc, what)
            elif kind == "phrase":
                if what in self.phr: self.patch_rel(pos, enc, self.phr[what])
                else: self.missing.add(what); self.patch_rel(pos, enc, stub)
        return bytes(self.code)


PHRASE_NAME = {"c_matches": "password matches", "hash_as": "password hash", "sign_token_as": "token sign", "read_token_as": "token read", "join_as": "join text", "v_part": "part of", "v_position": "position of", "v_find_one_of": "first of", "v_find_not_one_of": "first not of"}


def link(blocks, test=True):
    """phrases are laid as they are; the other top level units (program level names, handlers, settings) become the phrase "\0main", which runs them in order and then the start step"""
    from types import SimpleNamespace as NS
    units = [b.unit for b in blocks]
    phrases = [u for u in units if u.ops[0] in ("d_define", "d_start")]
    inits = [u for u in units if u.ops[0] not in ("d_define", "d_start")]
    glob = {}; seen = set()
    def scan(u):
        cur = 0
        for op in u.ops:
            o = abi.OPS[abi.OP_INDEX[op]]
            if op in ("d_remember", "d_buffer"): glob.setdefault(u.strings[cur + 1].decode(), len(glob))
            if op in RT: seen.add(RT[op])
            cur += o.nstr
        for k in u.children: scan(k)
    for u in units: scan(u)
    for r in sorted(seen): glob.setdefault(r, len(glob))
    gb = max([sum(op == "d_param" for op in u.ops) for u in phrases] + [0]) if glob else 0
    L = Linker(test, glob, gb)
    for u in phrases: L.top(u)
    start = any(u.ops[0] == "d_start" for u in phrases)
    loop = any(u.ops[0] == "d_define" and u.strings[0] == b"run loop" for u in phrases) and any(op in HANDLER_OPS or op == "d_port" for u in inits for op in u.ops)
    # the lines the program does not write itself (the store opens, the start step runs, the run loop serves) are SOURCE lines: they go through the compiler like every other line, the linker only appends the compiled ops
    tail = (['  do "store start"\n'] if loop else []) + (['  do "\0start"\n'] if start else []) + (['  do "run loop"\n'] if loop else [])
    tail_unit = refc.compile_source('define "main tail"\n' + "".join(tail))[0].unit.children[0] if tail else NS(ops=[], strings=[], children=[])
    ops = [op for u in inits for op in u.ops] + list(tail_unit.ops)
    strings = [x for u in inits for x in u.strings] + list(tail_unit.strings)
    if ops:
        L.top(NS(ops=["d_define"], strings=[b"\0main"], children=[NS(ops=ops, strings=strings, children=[k for u in inits for k in u.children])]))
    while L.pending:
        n, child = L.pending.pop(0)
        L.top(NS(ops=["d_define"], strings=[n.encode()], children=[child]))
    if L.hl or loop:
        for b in refc.compile_source(dispatch_source(L.hl, L.bg, L.arity)): L.top(b.unit)
        while L.pending:
            n, child = L.pending.pop(0)
            L.top(NS(ops=["d_define"], strings=[n.encode()], children=[child]))
    return L, L.finish()


def dispatch_source(hl, bg=(), arity=None):
    """Neno phrases written from the handlers the program registered (the d_route, before and on error operations of the program): a phrase cannot call a phrase it only knows by a held address,
    so the table of routes and the choice of the handler by its number are made here, in Neno, and compiled like every other phrase. The lines of the route table: METHOD PATTERN NUMBER."""
    q = lambda s: s.replace("\\", "\\\\").replace('"', '\\"')
    routes = "".join(q(f"{METHODS.get(s[0], s[0])} {s[1]} {n}") + "\\n" for op, n, s in hl if op == "d_route")
    befores = "".join(q(f"{(s[0] if s else '*')} {n}") + "\\n" for op, n, s in hl if op in ("d_before_all", "d_before_path"))
    err = next((n for op, n, s in hl if op == "d_on_error"), 0)
    out = [f'define "route table"\n  give back "{routes}"\n', f'define "before table"\n  give back "{befores}"\n', f'define "error handler"\n  give back {err}\n', 'define "run handler" taking n\n']
    for op, n, s in hl: out.append(f'  if the n is {n}\n    do "route handler {n}" as r\n')
    out.append("  give back 0\n")
    out.append('define "run task" taking name, a1, a2, a3 and a4\n')      # the phrases the program starts in the background, by name (a held name cannot be called either)
    for nm in bg:
        k = (arity or {}).get(nm)
        if k is None: raise SystemExit(f"start {nm} in the background: no such phrase")
        if k > 4: raise SystemExit(f"start {nm} in the background: more than 4 arguments")
        a = ["the a1", "the a2", "the a3", "the a4"][:k]
        w = "" if not a else " with " + (a[0] if k == 1 else ", ".join(a[:-1]) + " and " + a[-1])
        out.append(f'  if the name is "{q(nm)}"\n    do "{q(nm)}"{w} as r\n')
    out.append("  give back 0\n")
    return "\n".join(out)


SHIM = """stp x29, x30, [sp, #-128]!
    stp x19, x20, [sp, #16]
    stp x21, x22, [sp, #32]
    stp x23, x24, [sp, #48]
    stp x25, x26, [sp, #64]
    stp x27, x28, [sp, #80]
    mov x27, x0
    mov x16, x1
    mov x28, x1
    mov x20, x1
    mov x25, x2
    mov x24, x3
    mov x29, x4
    mov x22, #1
    mov x23, #0
    mov x26, #0
    blr x5
    mov x0, x29
    ldp x19, x20, [sp, #16]
    ldp x21, x22, [sp, #32]
    ldp x23, x24, [sp, #48]
    ldp x25, x26, [sp, #64]
    ldp x27, x28, [sp, #80]
    ldp x29, x30, [sp], #128
    ret"""      # from the C calling rules to ours; x5 = where the program starts


def load_native(blob):
    """puts the caller and the program into memory that may run; returns the two addresses"""
    import asmneno
    libc = ctypes.CDLL(None, use_errno=True)
    libc.mmap.restype = ctypes.c_void_p; libc.mmap.argtypes = [ctypes.c_void_p, ctypes.c_size_t] + [ctypes.c_int] * 3 + [ctypes.c_int64]
    libc.mprotect.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
    size = (1 << 14) + len(blob)
    at = libc.mmap(None, size, 3, 0x1002 if sys.platform == "darwin" else 0x22, -1, 0)
    if at in (None, ctypes.c_void_p(-1).value): raise SystemExit("no memory for the program")
    shim = asmneno.code([(SHIM, None)])[0][0]
    ctypes.memmove(at, shim, len(shim)); ctypes.memmove(at + (1 << 14), blob, len(blob))
    if libc.mprotect(at, size, 5): raise SystemExit(f"the program may not run here (error {ctypes.get_errno()})")
    if sys.platform == "darwin": libc.sys_icache_invalidate(ctypes.c_void_p(at), ctypes.c_size_t(size))
    return at, at + (1 << 14)


LIMIT = 100      # seconds a native test may run


def quiet_signals():
    """Trap and bad-memory signals end the process with _exit(signal number): no crash report, no popup. Stack overflow (SIGSEGV on the guard page) needs its own signal stack to run the handler."""
    libc = ctypes.CDLL(None)
    class Stack(ctypes.Structure): _fields_ = [("sp", ctypes.c_void_p), ("size", ctypes.c_size_t), ("flags", ctypes.c_int)]
    class Act(ctypes.Structure): _fields_ = [("handler", ctypes.c_void_p), ("mask", ctypes.c_uint32), ("flags", ctypes.c_int)]
    alt = ctypes.create_string_buffer(1 << 16); quiet_signals.keep = alt
    libc.sigaltstack(ctypes.byref(Stack(ctypes.cast(alt, ctypes.c_void_p), len(alt), 0)), None)
    act = Act(ctypes.cast(libc._exit, ctypes.c_void_p), 0, 1)      # 1 = SA_ONSTACK
    for sg in (4, 5, 6, 8, 10, 11, 12): libc.sigaction(sg, ctypes.byref(act), None)

def run_native(lib, entry):
    """runs the program in a child process (a trap ends the child only); the log buffer is shared memory, the output is what the program logged before it ended. Returns (text, how it ended)."""
    import mmap
    M = 1 << 20
    st, fr, mem = (ctypes.create_string_buffer(n) for n in (M, 4 * M, 64 * M))
    mm = mmap.mmap(-1, 4 * M)
    A = lambda b: (ctypes.addressof(b) + 15) & ~15
    log = ctypes.addressof(ctypes.c_char.from_buffer(mm))
    f = ctypes.CFUNCTYPE(ctypes.c_uint64, *[ctypes.c_uint64] * 6)(lib[0])
    pid = os.fork()
    if pid == 0:
        if not os.environ.get("NENO_NOSIG"): quiet_signals()
        f(A(st), A(fr), A(mem), A(mem) + 63 * M, log, lib[1] + entry)
        os._exit(0)
    end = time.time() + LIMIT
    while True:      # the child gets LIMIT seconds, then it is killed (SIGKILL leaves no crash report)
        done, status = os.waitpid(pid, os.WNOHANG)
        if done: break
        if time.time() > end:
            os.kill(pid, 9); os.waitpid(pid, 0); status = 0x100 * 99
            break
        time.sleep(0.05)
    data = bytes(mm[:4 * M]).split(b"\0", 1)[0]
    return data.decode(errors="replace"), ("finished" if status == 0 else f"trap or crash (exit code {os.waitstatus_to_exitcode(status)}, 5 = brk)")


def stage(name, folder, seen=None):
    seen = set() if seen is None else seen
    if name in seen: return
    seen.add(name); shutil.copy(ROOT / "plugins" / f"{name}.neno", folder / f"{name}.neno")
    for line in (ROOT / "plugins" / f"{name}.neno").read_text().splitlines():
        m = re.match(r"^use the ([a-z][a-z0-9_]*) plugin\s*$", line)
        if m: stage(m[1], folder, seen)


def test(names):
    tot = {}
    for n in names:
        d = Path(tempfile.mkdtemp(prefix="neno-native-"))
        (d / "plugins").mkdir(); stage(n, d / "plugins")
        (d / "test.neno").write_text((ROOT / "plugins" / f"{n}.test.neno").read_text())
        blocks = refc.compile_source((d / "test.neno").read_text(), path=d / "test.neno")
        vals = HERE / "values.neno"
        if vals.exists(): blocks += refc.compile_source(vals.read_text())
        have = {b.unit.strings[0] for b in blocks if b.unit.ops[0] == "d_define"}
        blocks += [b for b in refc.compile_source((ROOT / "plugins" / "bytes.neno").read_text()) if b.unit.strings[0] not in have]      # the phrases behind the built in word ops v_part, v_position, v_find_one_of, v_find_not_one_of
        starts = [b for b in blocks if b.unit.ops[0] == "d_start"]
        order = [b for b in blocks if b.unit.ops[0] == "d_define"] + starts
        try:
            L, blob = link(order)
        except SystemExit as e:
            print(f"{n}: LINK FAIL {str(e)[:300]}"); tot[n] = (0, 0); continue
        lib = load_native(blob)
        text, how = run_native(lib, L.phr.get("\0main", L.phr.get("\0start"))); out = text.splitlines()
        exp = (ROOT / "plugins" / f"{n}.expect").read_text().splitlines()
        ok = sum(1 for a, b in zip(out, exp) if a == b)
        first = next((i for i, (a, b) in enumerate(zip(out, exp)) if a != b), None)
        print(f"{n}: {ok} of {len(exp)} lines equal (native output lines {len(out)}, {how}); blob {len(blob)} bytes; unresolved phrase calls: {sorted(L.missing) or 'none'}" +
              (f"; first difference at line {first + 1}: got {out[first][:60]!r} want {exp[first][:60]!r}" if first is not None else ""))
        if os.environ.get("NENO_DIFF"):
            for i in [i for i, (a, b) in enumerate(zip(out, exp)) if a != b][:int(os.environ["NENO_DIFF"])]: print(f"  line {i + 1}: got {out[i][:70]!r} want {exp[i][:70]!r}")
        tot[n] = (ok, len(exp)); shutil.rmtree(d, ignore_errors=True)
    return tot


if __name__ == "__main__":
    arg_target(sys.argv)          # --target linux-arm64 (default) | linux-x86 | macos-arm64
    if TARGET == "linux-x86" and sys.argv[1:2] == ["test"]:      # an x86 blob cannot run on this Mac: the test runs it in the x86-64 emulator (serve_test.py plugin NAME), the log goes out with the real write call
        v = os.path.expanduser("~/.cache/neno-l3-venv/bin/python3")
        for n in sys.argv[2:] or ["bytes", "crypto", "json", "text", "login"]:
            r = subprocess.run([v, "-I", str(HERE / "serve_test.py"), "plugin", n, "--target", "linux-x86"], capture_output=True, text=True)
            print(r.stdout.strip().splitlines()[-1] if r.stdout.strip() else f"{n}: CRASH {r.stderr.strip()[-200:]}")
        sys.exit(0)
    if sys.argv[1:2] == ["test1"]:
        test(sys.argv[2:])
    elif sys.argv[1:2] == ["test"]:
        for n in sys.argv[2:] or ["bytes", "crypto", "json", "text", "login"]:      # one process per test: a trap (brk) ends the process
            r = subprocess.run([sys.executable, "-I", __file__, "test1", n], capture_output=True, text=True)
            print(r.stdout.strip() or f"{n}: CRASH rc={r.returncode} (trap in native code) {r.stderr.strip()[-200:]}")
    else:
        print(__doc__)
