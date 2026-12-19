#!/usr/bin/env python3
"""Neno 0.2: one FIXED aarch64 instruction group per operation of tools/assemble/abi.py (no routine under a program).
Registers: x27 value stack, x28 frame, x26 flag, x25 memory top, x24 memory end, x22/x23 pending chain join (flag = (flag & x22) | x23),
           x20 free frame area, x21 base of the call being built, x16 callee frame base (call input), x17 call target, x29 log buffer (Mac test group only).
Value = 16 bytes (tag, value): 0 missing, 1 whole number, 2 bytes (address of {length, bytes}).
A group = `b S`, a pool of 32-bit data words (zero in the model's output) and one `brk` (the one error exit), then the code at S (no pool, no brk: no `b`).
Data words: text/phrase/block distances are relative to the word's own address (word = target - address of the word); slots are byte offsets in the frame.
Usage: groups.py table | selftest"""
import os, re, sys, struct, itertools
from pathlib import Path
sys.path[:0] = [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parents[1] / "assemble")]
import abi
import asmneno

PUSH = "stp x0, x1, [x27], #16"
def POP(a="x0", b="x1"): return f"ldp {a}, {b}, [x27, #-16]!"
def SLOT(w, r="x9"): return f"add {r}, x28, #${w}"          # a slot of the frame: the byte offset is the field of this one instruction
FOLD = "and x26, x26, x22\n orr x26, x26, x23\n mov x22, #1\n mov x23, #0"
def JUMP(w): return f"b ${w}"
def ADDR(w, wl, r="x9"):                                   # the address of a phrase at any distance (4 GB): adrp (the page, a field) + add (the low 12 bits, a field), both written by the shell as zero fields
    return f".inst 0x9000000{r[1:]} | ((${w} & 3) << 29) | ((${w} >> 2) << 5)\n add {r}, {r}, #${wl}"
def CALL(w): return f"bl ${w}"                                # only ever a compiled Neno phrase
def NUM(w, r="1"): return f"adr x{r}, #${w}\n ldr x{r}, [x{r}]"          # a number literal is a 64 bit word in the data (like a text), the field is its distance
def COLD(w, *pairs, kinds=False):          # cold path: call the Neno phrase whose distance is data word w; arguments are register pairs (tag, value); the answer is left on the value stack
    ex = " add x4, x0, x2, lsl #2\n mov x5, #1\n stp x5, x4, [x20], #16\n" if kinds else ""       # kinds: a whole number 4 * tag of the first + tag of the second, so the phrase can tell a number from a text
    return "mov x16, x20\n" + "".join(f" stp {a}, {b}, [x20], #16\n" for a, b in pairs) + ex + CALL(w) + f"\n sub x20, x20, #{16 * (len(pairs) + bool(kinds))}"

# A data word is a FIELD of one instruction (not a separate word): the immediate of add / mov, the offset of adr / b / bl. The model writes the field as zero, the linker fills it from the unit's string list.
# kind -> encoding. Each use of a word in the asm text is `$name` (a number word is `$name_lo` and `$name_hi`); the assembler gets a marker value, the field is found by it and zeroed.
ENC = {"slotq": "q12", "pslot": "q12", "slot": "imm12", "hid": "imm12", "ifslot": "imm12", "rt": "imm12", "size": "imm16", "gbase": "imm16", "gcount": "imm16", "numd": "adr", "text": "adr", "phrase": "pg21", "phlo": "lo12", "hnd": "pg21", "hndlo": "lo12",
       "phrb": "b26", "endj": "b26", "rtd": "imm12", "blk": "b26", "cold": "b26", "cold2": "b26", "phr": "b26"}
MASK = {"q12": 0x003FFC00, "imm12": 0x003FFC00, "imm16": 0x001FFFE0, "lo16": 0x001FFFE0, "hi16": 0x001FFFE0, "adr": 0x60FFFFE0, "pg21": 0x60FFFFE0, "lo12": 0x003FFC00, "b26": 0x03FFFFFF}
def marker(enc, i): return {"q12": 0xD00 + i, "imm12": 0xD00 + i, "imm16": 0xD000 + i, "lo16": 0xD000 + i, "hi16": 0xE000 + i, "adr": 0x40000 + 4 * i, "pg21": 0x40000 + 4 * i, "lo12": 0xD00 + i, "b26": 0x1000000 + 4 * i}[enc]
def field_at(enc, w):
    """the value of the field when the instruction word w is of the kind of the encoding, else None"""
    if enc == "q12": return (w >> 10) & 0xFFF if (w & 0xFFC00000) in (0x3DC00000, 0x3D800000) else None          # ldr / str q, [x28, #slot * 16]
    if enc == "imm12": return (w >> 10) & 0xFFF if (w & 0xFFC00000) == 0x91000000 else None
    if enc in ("imm16", "lo16"): return (w >> 5) & 0xFFFF if (w & 0xFFE00000) == 0x52800000 else None
    if enc == "hi16": return (w >> 5) & 0xFFFF if (w & 0xFFE00000) == 0x72A00000 else None
    if enc == "adr": return ((((w >> 5) & 0x7FFFF) << 2) | ((w >> 29) & 3)) if (w & 0x9F000000) == 0x10000000 else None
    if enc == "pg21": return ((((w >> 5) & 0x7FFFF) << 2) | ((w >> 29) & 3)) if (w & 0x9F000000) == 0x90000000 else None
    if enc == "lo12": return (w >> 10) & 0xFFF if (w & 0xFFC00000) == 0x91000000 else None
    if enc == "b26": return ((w & 0x3FFFFFF) << 2) if (w & 0x7C000000) == 0x14000000 else None

GROUPS = {}     # name -> (asm text, words [(wname, kind, stringindex)], loop label or None)
def mk(name, words, code, loop=None, trap=None):
    trap = ("@trap" in code) if trap is None else trap
    ph = {}
    for i, (w, kind, _) in enumerate(words):
        ph[w] = marker(ENC[kind], i) * (16 if ENC[kind] == "q12" else 1)      # q12: the field counts 16 byte slots, the assembler wants the byte offset
    code = re.sub(r"\$(\w+)", lambda m: str(ph[m[1]]), code)
    body = ["b @S", "@trap: brk #70", "@S:"] if trap else []
    code = "\n".join(x.strip() for x in code.strip().split("\n"))
    txt = "\n".join(body + [code])
    pre = "G_" + re.sub(r"\W", "_", name)
    GROUPS[name] = (re.sub(r"@(\w+)", lambda m: f"{pre}_{m[1]}", txt), words, loop and f"{pre}_{loop}")

W = lambda w, kind, i=None: (w, kind, i)

# More memory: x24 is the end of the OPENED part of the reserved range. When the next free address passes it, the main area opens whole steps of 1 MB up to there (mprotect) and goes on;
# the system says no = the error exit. A separate work area (its record at x19 has a way back at 8) has a fixed end and never opens more. Memory above x25 is always zero: new pages are, and
# the leave of a phrase clears what it gives back. Keeps x1 to x3; uses x0, x4, x5, x8 to x11.
OPEN_CALL = " mov w8, #226\n svc #0\n cbnz x0, @trap"
GROW = f""" cmp x25, x24
 b.ls @roomy
 ldr x9, [x19, #8]
 cbnz x9, @trap
 mov x9, x1
 mov x10, x2
 mov x11, x3
 add x5, x25, #256, lsl #12
 lsr x5, x5, #20
 lsl x5, x5, #20
 ldr x4, [x19, #16]
 cmp x5, x4
 b.hi @trap
 mov x0, x24
 sub x1, x5, x24
 mov x2, #3
{OPEN_CALL}
 mov x24, x5
 mov x1, x9
 mov x2, x10
 mov x3, x11
@roomy:
"""

# ---- values
mk("v_str", [W("t", "text", 0)], f"adr x1, #$t\n mov x0, #2\n {PUSH}")
mk("v_num", [W("n", "numd", 0)], f"{NUM('n')}\n mov x0, #1\n {PUSH}")
mk("v_held", [W("s", "slotq", 0)], "ldr q0, [x28, #$s]\n str q0, [x27], #16")
mk("remember_as", [W("s", "slotq", 0)], "ldr q0, [x27, #-16]!\n str q0, [x28, #$s]")
mk("v_length", [W("c", "cold")], f"""{POP()}
 cmp x0, #1
 b.ne @a
 {COLD('c', ('x0', 'x1'))}
 {POP()}
@a: cmp x0, #2
 b.ne @z
 ldr x1, [x1]
@z: mov x0, #1
 {PUSH}""")
mk("v_byte_at", [W("s", "slot", 0), W("c", "cold")], f"""{POP()}
 {SLOT('s')}
 ldp x2, x3, [x9]
 cmp x2, #2
 ccmp x0, #1, #0, eq
 b.ne @k
 ldr x4, [x3]
 cmp x1, x4
 b.hs @k
 add x3, x3, #8
 ldrb w1, [x3, x1]
 mov x0, #1
 {PUSH}
 b @e
@k: {COLD('c', ('x2', 'x3'), ('x0', 'x1'), kinds=True)}
@e:""")

# (each 32 bit number is the upper half of the 8 bytes that start 4 before it: the length word in front of the buffer makes that safe for the first one)
# the sum of N products of signed 16 bit numbers at P of A and signed 32 bit numbers at Q of B (little endian, 64 bit sum): pushed N, P, Q. Ranges are checked in both buffers (a failure is the trap, as put_byte); count 0 gives 0
mk("v_dot_sum", [W("a", "slot", 0), W("b", "slot", 1)], f"""{POP('x0', 'x1')}
 {POP('x2', 'x3')}
 {POP('x4', 'x5')}
 {SLOT('a', 'x9')}
 ldp x6, x7, [x9]
 {SLOT('b', 'x10')}
 ldp x8, x9, [x10]
 cmp x0, #1
 ccmp x2, #1, #0, eq
 ccmp x4, #1, #0, eq
 ccmp x6, #2, #0, eq
 ccmp x8, #2, #0, eq
 b.ne @trap
 ldr x10, [x7]
 subs x10, x10, x3
 b.lo @trap
 cmp x5, x10, lsr #1
 b.hi @trap
 ldr x11, [x9]
 subs x11, x11, x1
 b.lo @trap
 cmp x5, x11, lsr #2
 b.hi @trap
 add x7, x7, x3
 add x9, x9, x1
 mov x1, #0
 cbz x5, @d
 add x7, x7, #8
 add x9, x9, #4
@l: ldrb w4, [x7], #1
 ldrb w2, [x7], #1
 orr x4, x4, x2, lsl #8
 lsl x4, x4, #48
 add x4, xzr, x4, asr #48
 ldr x6, [x9], #4
 add x6, xzr, x6, asr #32
 mul x4, x4, x6
 add x1, x1, x4
 subs x5, x5, #1
 b.ne @l
@d: mov x0, #1
 {PUSH}""")

mk("put_byte", [W("s", "slot", 0)], f"""{POP()}
 {POP('x2', 'x3')}
 {SLOT('s')}
 ldp x4, x5, [x9]
 cmp x0, #1
 ccmp x2, #1, #0, eq
 ccmp x4, #2, #0, eq
 b.ne @trap
 ldr x6, [x5]
 cmp x1, x6
 b.hs @trap
 cmp x3, #255
 b.hi @trap
 add x5, x5, #8
 strb w3, [x5, x1]""")
mk("make_buffer", [W("s", "slot", 0)], f"""{POP()}
 cmp x0, #1
 b.ne @trap
 lsr x4, x1, #47
 cbnz x4, @trap
 mov x2, x25
 add x3, x1, #23
 and x3, x3, #-16
 add x25, x25, x3
{GROW} str x1, [x2]
 mov x1, x2
 mov x0, #2
 {SLOT('s')}
 stp x0, x1, [x9]""")
# copy N bytes from P of A to Q of B: pushed N, P, Q. Ranges checked in both; overlap safe (copies backwards when the target is above the source)
mk("copy_bytes", [W("a", "slot", 0), W("b", "slot", 1), W("c", "cold")], f"""{POP('x0', 'x1')}
 {POP('x2', 'x3')}
 {POP('x4', 'x5')}
 {SLOT('a', 'x9')}
 ldp x6, x7, [x9]
 {SLOT('b', 'x10')}
 ldp x8, x9, [x10]
 cmp x6, #1
 b.ne @q
 stp x0, x1, [x27], #16
 stp x2, x3, [x27], #16
 stp x4, x5, [x27], #16
 stp x8, x9, [x27], #16
 {COLD('c', ('x6', 'x7'))}
 {POP('x6', 'x7')}
 {POP('x8', 'x9')}
 {POP('x4', 'x5')}
 {POP('x2', 'x3')}
 {POP('x0', 'x1')}
@q: cmp x0, #1
 ccmp x2, #1, #0, eq
 ccmp x4, #1, #0, eq
 ccmp x6, #2, #0, eq
 ccmp x8, #2, #0, eq
 b.ne @trap
 ldr x10, [x7], #8
 ldr x11, [x9], #8
 cmp x5, x10
 b.hi @trap
 sub x12, x10, x5
 cmp x3, x12
 b.hi @trap
 cmp x5, x11
 b.hi @trap
 sub x12, x11, x5
 cmp x1, x12
 b.hi @trap
 add x7, x7, x3
 add x9, x9, x1
 cmp x9, x7
 b.hi @k
@f: cbz x5, @e
 ldrb w2, [x7], #1
 strb w2, [x9], #1
 sub x5, x5, #1
 b @f
@k: add x7, x7, x5
 add x9, x9, x5
@g: cbz x5, @e
 ldrb w2, [x7, #-1]!
 strb w2, [x9, #-1]!
 sub x5, x5, #1
 b @g
@e:""")

# ---- arithmetic: both whole numbers and no overflow stay in the group; anything else (missing, text, decimals, overflow, divide by zero) takes the cold path to a Neno phrase
def arith(name, op):
    mk(name, [W("s", "slot", 0), W("c", "cold")], f"""{POP()}
 {POP('x2', 'x3')}
 cmp x0, #1
 ccmp x2, #1, #0, eq
 b.ne @k
 {op}
 b @st
@k: {COLD('c', ('x2', 'x3'), ('x0', 'x1'), kinds=True)}
 {POP('x0', 'x5')}
@st: {SLOT('s')}
 stp x0, x5, [x9]""", trap=False)
arith("plus_as", "adds x5, x3, x1\n b.vs @k")
arith("minus_as", "subs x5, x3, x1\n b.vs @k")
arith("times_as", "smulh x4, x3, x1\n mul x5, x3, x1\n cmp x4, x5, asr #63\n b.ne @k")
arith("divided_by_as", "cbz x1, @k\n cmn x1, #1\n b.eq @k\n sdiv x4, x3, x1\n msub x6, x4, x1, x3\n cbnz x6, @k\n mov x5, x4")
arith("remainder_as", "cbz x1, @k\n cmn x1, #1\n b.eq @k\n sdiv x4, x3, x1\n msub x5, x4, x1, x3")
arith("and_bits_as", "and x5, x3, x1")
arith("or_bits_as", "orr x5, x3, x1")
arith("xor_bits_as", "eor x5, x3, x1")
arith("shl_as", "cmp x1, #63\n b.hi @k\n lsl x5, x3, x1")
arith("shr_as", "cmp x1, #63\n b.hi @k\n lsr x5, x3, x1")

# ---- conditions (flag in x26)
mk("c_missing", [], f"{POP()}\n cmp x0, #0\n cset x26, eq")
mk("c_empty", [], f"{POP()}\n mov x26, #0\n cmp x0, #2\n b.ne @d\n ldr x2, [x1]\n cmp x2, #0\n cset x26, eq\n@d:")
EQ = f"""{POP()}
 {POP('x2', 'x3')}
 mov x26, #0
 cmp x0, #1
 ccmp x2, #1, #0, eq
 b.ne @t
 cmp x1, x3
 cset x26, eq
 b @d
@t: cmp x0, #2
 ccmp x2, #2, #0, eq
 b.ne @k
 ldr x4, [x1], #8
 ldr x5, [x3], #8
 cmp x4, x5
 b.ne @d
 cbz x4, @h
@l: ldr x6, [x1], #8
 ldr x7, [x3], #8
 cmp x6, x7
 b.ne @d
 subs x4, x4, #8
 b.hi @l
@h: mov x26, #1
 b @d
@k: {COLD('c', ('x2', 'x3'), ('x0', 'x1'), kinds=True)}
 {POP()}
 cmp x1, #0
 cset x26, ne
@d:"""       # texts are compared a word at a time (the bytes after the end of a text, up to the next 8, are zero in every text and buffer); missing and mixed kinds go to "cold equal"
mk("c_equal", [W("c", "cold")], EQ)
mk("c_not_equal", [W("c", "cold")], "hint #6\n" + EQ + "\n eor x26, x26, #1")
for nm, cc in (("c_more", "gt"), ("c_less", "lt"), ("c_at_least", "ge"), ("c_at_most", "le")):
    mk(nm, [W("c", "cold")], f"""{POP()}
 {POP('x2', 'x3')}
 cmp x0, #1
 ccmp x2, #1, #0, eq
 b.ne @k
 cmp x3, x1
 cset x26, {cc}
 b @d
@k: {COLD('c', ('x2', 'x3'), ('x0', 'x1'), kinds=True)}
 {POP()}
 cmp x1, #0
 cset x26, ne
@d:""")
mk("c_and_next", [], "and x22, x22, x26")                                  # x22: the and chain so far, x23: the or of the finished chains; if_then / repeat_while fold them
mk("c_or_next", [], "and x9, x22, x26\n orr x23, x23, x9\n mov x22, #1")
mk("c_push", [], "stp x26, xzr, [x27], #16")
mk("c_and", [], f"{POP()}\n and x26, x26, x0")
mk("c_or", [], f"{POP()}\n orr x26, x26, x0")

# ---- blocks. The linker lays a child unit right after the group that owns it and fills the block distance. The condition unit of repeat_while goes BEFORE its group.
mk("if_then", [W("f", "ifslot"), W("b", "blk")], f"""{FOLD}
 {SLOT('f')}
 str x26, [x9]
 cbnz x26, @r
 {JUMP('b')}
@r:""")
mk("otherwise_then", [W("f", "ifslot"), W("b", "blk")], f"""{SLOT('f')}
 ldr x10, [x9]
 cbz x10, @r
 {JUMP('b')}
@r:""")
mk("repeat_while", [W("b", "blk")], f"""{FOLD}
 cbnz x26, @r
 {JUMP('b')}
@r:""")
mk("for_range", [W("s", "slot", 0), W("h", "hid"), W("b", "blk")], f"""{POP()}
 {POP('x2', 'x3')}
 cmp x0, #1
 ccmp x2, #1, #0, eq
 b.ne @trap
 {SLOT('h')}
 sub x3, x3, #1
 str x3, [x9]
 str x1, [x9, #16]
@top: {SLOT('h')}
 ldr x3, [x9]
 ldr x1, [x9, #16]
 add x3, x3, #1
 str x3, [x9]
 cmp x3, x1
 b.le @r
 {JUMP('b')}
@r: {SLOT('s', 'x10')}
 mov x0, #1
 stp x0, x3, [x10]""", loop="top")
mk("for_each_in", [W("s", "slot", 0), W("h", "hid"), W("b", "blk")], f"""{POP()}
 cmp x0, #2
 b.ne @trap
 {SLOT('h')}
 str x1, [x9]
 str xzr, [x9, #16]
@top: {SLOT('h')}
 ldr x1, [x9]
 ldr x3, [x9, #16]
 ldr x4, [x1]
 cmp x3, x4
 b.lo @r
 {JUMP('b')}
@r: add x4, x1, #8
 ldrb w5, [x4, x3]
 add x3, x3, #1
 str x3, [x9, #16]
 {SLOT('s', 'x10')}
 mov x0, #1
 stp x0, x5, [x10]""", loop="top")

# ---- phrases: entry and leave. d_start has its own entry bytes (w22 instead of x22); the harness sets x16 and x20.
ENTRY = """stp x28, x30, [sp, #-64]!
 stp x25, x20, [sp, #16]
 stp x21, x22, [sp, #32]
 str x23, [sp, #48]
 mov x28, x16
 mov w12, #$z
 add x12, x28, x12
@l: cmp x20, x12
 b.hs @d
 stp xzr, xzr, [x20], #16
 b @l
@d: mov x20, x12
 mov MOV22, #1
 mov x23, #0"""
ENTRY += """
 mov w3, #$gb
 mov w4, #$gn
 orr x5, x3, x4, lsl #32
 str x5, [sp, #56]
 ldr x2, [sp]
 add x2, x2, x3
 add x5, x28, x3
 add x4, x2, x4
@m: cmp x2, x4
 b.hs @e
 ldp x6, x7, [x2], #16
 stp x6, x7, [x5], #16
 b @m
@e:"""      # the program level names (d_remember, d_buffer) have the same slots in every frame: copied in from the caller's frame here, copied back at the leave
ENTRYW = [W("z", "size"), W("gb", "gbase"), W("gn", "gcount")]
mk("d_define", ENTRYW, ENTRY.replace("MOV22", "x22"))
mk("d_start", ENTRYW, ENTRY.replace("MOV22", "w22"))
mk("d_param", [], "nop")
mk("d_said", [], "hint #1")
mk("reserved_139", [], "hint #2")
LEAVE = """ldr x7, [sp, #56]
 lsr x8, x7, #32
 cbz x8, @gk
 mov w7, w7
 ldr x9, [sp]
 add x9, x9, x7
 add x10, x28, x7
 add x8, x10, x8
@gl: ldp x11, x12, [x10], #16
 stp x11, x12, [x9], #16
 cmp x10, x8
 b.lo @gl
@gk: ldp x0, x1, [x27, #-16]
 ldr x2, [sp, #16]
 cmp x0, #2
 b.ne @b
 cmp x1, x2
 b.lo @b
 ldr x3, [x1]
 add x3, x3, #23
 and x3, x3, #-16
 mov x4, x2
 add x5, x2, x3
 cmp x1, x2
 str x2, [x27, #-8]
 b.eq @c
@a: ldr x6, [x1], #8
 str x6, [x4], #8
 cmp x4, x5
 b.lo @a
@c: mov x2, x5
@b: mov x4, x2
@y: cmp x4, x25
 b.hs @x
 stp xzr, xzr, [x4], #16
 b @y
@x: mov x25, x2
 ldp x28, x30, [sp]
 ldr x20, [sp, #24]
 ldp x21, x22, [sp, #32]
 ldr x23, [sp, #48]
 add sp, sp, #64
 ret"""
mk("give_back", [], LEAVE)
mk("do_begin", [W("p", "phrase", 0), W("pl", "phlo", 0)], f"{ADDR('p', 'pl')}\n mov x21, x20\n str x9, [x20], #16")
mk("do_with", [], f"{POP()}\n stp x0, x1, [x20], #16")
mk("do_end", [], "ldr x9, [x21]\n add x16, x21, #16\n blr x9\n mov x20, x21\n sub x27, x27, #16")
mk("do_end_as", [W("s", "slotq", 0)], "ldr x9, [x21]\n add x16, x21, #16\n blr x9\n mov x20, x21\n ldr q0, [x27, #-16]!\n str q0, [x28, #$s]")

# ---- log: the real group writes with the Linux write call; the Mac test group appends to the buffer at x29 (the harness reads it)
LOGHEAD = f"""{POP()}
 cmp x0, #1
 b.ne @a
 {COLD('c', ('x0', 'x1'))}
 {POP()}
@a: mov x2, #0
 cbz x0, @w
 ldr x2, [x1], #8
@w:"""
mk("log_pop", [W("c", "cold")], LOGHEAD + """
 mov x0, #1
 mov w8, #64
 svc #0
 mov w9, #10
 strb w9, [sp, #-16]!
 mov x1, sp
 mov x2, #1
 mov x0, #1
 mov w8, #64
 svc #0
 add sp, sp, #16""")
mk("log_pop@test", [W("c", "cold")], LOGHEAD + """
@l: cbz x2, @n
 ldrb w3, [x1], #1
 strb w3, [x29], #1
 sub x2, x2, #1
 b @l
@n: mov w3, #10
 strb w3, [x29], #1""")
# ---- end the program (Linux numbering: write 64, exit_group 94)
STOP = "cmp x0, #2\n b.ne @trap\n ldr x2, [x1], #8\n mov x0, #2\n mov w8, #64\n svc #0"
mk("stop_with", [], f"{POP()}\n {STOP}\n mov x0, #1\n mov w8, #94\n svc #0")
mk("fail_with", [], f"{POP()}\n {STOP}\n mov w0, #1\n mov w8, #94\n svc #0")
mk("stop_with_status", [], f"""{POP('x4', 'x5')}
 {POP()}
 {STOP}
 mov x0, #1
 cmp x4, #1
 b.ne @e
 sub x6, x5, #1
 cmp x6, #254
 csel x0, x5, x0, ls
@e: mov w8, #94
 svc #0""")
# ---- system call (Linux aarch64 numbering; on the Mac it can only be assembled, not run)
mk("sys_begin", [W("n", "numd", 0)], f"mov x21, x20\n {NUM('n', '9')}\n str x9, [x20], #16")
mk("sys_with", [], f"{POP('x2', 'x3')}\n stp x2, x3, [x20], #16")
SYS = "ldr x8, [x21]\n" + "".join(f" ldp x10, x11, [x21, #{16 + 16 * j}]\n cmp x10, #2\n add x12, x11, #8\n csel x{j}, x12, x11, eq\n" for j in range(6))
mk("sys_end_as", [W("s", "slot", 0)], SYS + f""" svc #0
 mov x20, x21
 mov x1, x0
 mov x0, #1
 {SLOT('s')}
 stp x0, x1, [x9]""")
# ---- task switch: make_stack holds the number of a 16 byte record; switch_stack saves the registers and the continue address in the running stack and continues the other
mk("make_stack", [W("s", "slot", 0)], f"""{POP()}
 cmp x0, #1
 b.ne @trap
 mov x2, x25
 add x25, x25, #16
{GROW} str xzr, [x2]
 mov x1, x2
 mov x0, #1
 {SLOT('s')}
 stp x0, x1, [x9]""")
mk("switch_stack", [W("a", "slot", 0), W("b", "slot", 1)], f"""{SLOT('a')}
 ldr x10, [x9, #8]
 {SLOT('b')}
 ldr x11, [x9, #8]
 str x10, [x11, #8]
 stp x19, x20, [sp, #-112]!
 stp x21, x22, [sp, #16]
 stp x23, x24, [sp, #32]
 stp x25, x26, [sp, #48]
 stp x27, x28, [sp, #64]
 stp x29, x30, [sp, #80]
 adr x12, @c
 str x12, [sp, #96]
 mov x12, sp
 str x12, [x10]
 ldr x12, [x11]
 mov sp, x12
 ldr x13, [sp, #96]
 br x13
@c: ldp x19, x20, [sp]
 ldp x21, x22, [sp, #16]
 ldp x23, x24, [sp, #32]
 ldp x25, x26, [sp, #48]
 ldp x27, x28, [sp, #64]
 ldp x29, x30, [sp, #80]
 add sp, sp, #112""")

# ---- the glue the linker appends (same bytes everywhere, not ops): jump back to a loop top; give back "missing" at the end of a phrase body
mk("goto", [W("b", "blk")], JUMP("b"), trap=False)
mk("end_of_body", [], "mov x0, #0\n mov x1, #0\n" + PUSH + "\n" + LEAVE)

# ---- phrase-call groups: pops become the first arguments, then one argument per T (text) or H (held value) string; S (hold the answer) strings take the answer
# mode: push (answer stays on the stack), flag (answer 1/0 into the flag), drop, slot
ROLES = {"find_one_begin": "TTT", "find_all": "ST", "find_all_begin": "TTT", "find_among": "STTTH", "hash_as": "S", "sign_token_as": "S", "slug_as": "S",
         "read_token_as": "S", "random_as": "TS", "round_as": "TS", "lowercase_as": "S", "join_as": "S", "paginate": "HT", "increase": "TH", "decrease": "TH",
         "set_field": "TH", "sort_by": "HT", "sort_by_desc": "HT", "read_file_as": "S", "take_over": "S", "v_field": "TH", "v_field_named": "H",
         "set_field_named": "H", "v_count": "H", "update_begin": "H", "remove_held": "H"}
PHRASE_OPS = ("v_now c_contains reply_text reply_json reply_empty find_one_begin find_one_end find_all find_all_begin find_all_end add_to update_begin update_end remove_held hash_as "
              "sign_token_as slug_as paginate v_field v_count c_starts c_matches reply_json_in reply_error redirect remove_all set_field increase decrease lowercase_as sort_by sort_by_desc "
              "random_as read_token_as find_among where_also read_file_as write_file row_begin row_field row_add write_file_part v_position v_find_one_of v_find_not_one_of v_part "
              "v_field_named set_field_named where_less where_more where_has round_as where_also_less where_also_more where_also_has where_or wait_seconds wait_read wait_write take_over "
              "join_as c_none v_argument bg_begin bg_with bg_end").split()
PAIR_END = "find_one_end find_all_end update_end add_to row_add".split()      # the end of a begin / end pair holds its answer under the held name of the begin: the slot is a data word the linker fills from the begin (kind "pslot", no string of its own)
HOLD_BACK = "set_field increase decrease set_field_named paginate sort_by sort_by_desc".split()      # the answer is written back to the held name the op reads (the H slot): the row or list changed in place
FRAME_OPS = ("d_port d_table d_field d_cors v_path v_query v_body_field v_body v_header v_new v_it status header_set must_have_field d_field_num d_field_flag d_field_time d_unique "
             "d_default d_files v_env v_bearer v_caller_address d_table_memory").split()
UNRESOLVED = {}

# ---- the ops that were open: program level names, handlers, rows, background runs, a stack that runs a phrase
# program level names: the slots are the same in every frame (the linker puts them after the parameters); entry and leave copy them in and out (see ENTRY, LEAVE)
mk("d_remember", [W("t", "text", 0), W("s", "slotq", 1), W("c", "cold")], f"""adr x1, #$t
 mov x0, #2
 {COLD('c', ('x0', 'x1'))}
 ldr q0, [x27, #-16]!
 str q0, [x28, #$s]""")
mk("d_buffer", [W("n", "numd", 0), W("s", "slot", 1)], f"""{NUM('n')}
 lsr x4, x1, #47
 cbnz x4, @trap
 mov x2, x25
 add x3, x1, #23
 and x3, x3, #-16
 add x25, x25, x3
{GROW} str x1, [x2]
 mov x0, #2
 {SLOT('s')}
 stp x0, x2, [x9]""")
# handlers: a record {next, kind, method, path, handler} in a circular list; the slot holds the last record (so the first is its next). The handler is a phrase of no parameters (the linker lays the child unit as one)
def handler_group(op, kind, texts):
    words = [W(n, "text", i) for i, n in enumerate(texts)] + [W("h", "hnd"), W("hl", "hndlo"), W("r", "rt")]
    code = ["mov x2, x25", "add x25, x25, #48", *GROW.strip().split("\n"), f"mov x6, #{kind}", "str x6, [x2, #8]", "stp xzr, xzr, [x2, #16]"]
    for i, n in enumerate(texts):
        code += [f"adr x3, #${n}", f"str x3, [x2, #{16 + 8 * i}]"]
    code += [ADDR("h", "hl", "x5"), "str x5, [x2, #32]", SLOT("r"), "ldr x7, [x9, #8]", "cbz x7, @f", "ldr x8, [x7]", "str x8, [x2]", "str x2, [x7]", "b @g",
             "@f: str x2, [x2]", "@g: mov x0, #1", "stp x0, x2, [x9]"]
    mk(op, words, "\n".join(code))
handler_group("d_route", 1, ["m", "p"]); handler_group("d_before_all", 2, []); handler_group("d_before_path", 3, ["p"]); handler_group("d_on_error", 4, [])
# for each row of a held list (a JSON array text): "row after" gives the position after the next row (0 when there is none), "row at" the row text (Neno phrases in values.neno)
mk("for_each", [W("s", "slot", 0), W("l", "slot", 1), W("h", "hid"), W("b", "blk"), W("c", "cold"), W("d", "cold2")], f"""{SLOT('l')}
 ldp x0, x1, [x9]
 cmp x0, #2
 b.eq @k
 {JUMP('b')}
@k: {SLOT('h')}
 stp x0, x1, [x9]
 mov x2, #1
 stp x2, xzr, [x9, #16]
@top: {SLOT('h')}
 ldp x0, x1, [x9]
 ldp x2, x3, [x9, #16]
 {COLD('c', ('x0', 'x1'), ('x2', 'x3'))}
 {POP()}
 {SLOT('h')}
 stp x0, x1, [x9, #32]
 cbz x1, @e
 ldp x0, x1, [x9]
 ldp x2, x3, [x9, #16]
 {COLD('d', ('x0', 'x1'), ('x2', 'x3'))}
 {POP()}
 {SLOT('s', 'x10')}
 stp x0, x1, [x10]
 {SLOT('h')}
 ldr x2, [x9, #40]
 str x2, [x9, #24]
 b @x
@e: {JUMP('b')}
@x:""", loop="top")
# background runs: bg_begin (the phrase name), bg_with (one argument each) and bg_end are phrase calls (PHRASE_OPS): Neno phrases keep the queue and the loop runs it (a record in memory cannot be read or called from Neno)
# a stack that runs a phrase: the region (size N) is cut in eighths: machine stack 1, value stack 1, frames 2, memory 4. It is made to look as if switch_stack had saved it, with the landing pad as the place to continue.
# The pad sets the registers, runs the phrase, then continues the stack that last switched to this one (its record is at [record + 8], set by switch_stack)
mk("make_stack_for", [W("p", "phrb", 0), W("s", "slot", 1)], f"""{POP()}
 cmp x0, #1
 b.ne @trap
 mov x2, x25
 add x3, x1, #15
 and x3, x3, #-16
 add x25, x25, x3
 add x25, x25, #16
{GROW} add x4, x2, #16
 lsr x5, x3, #3
 and x5, x5, #-16
 add x6, x4, x5
 add x7, x6, x5
 add x14, x4, x3
 add x9, x4, x5, lsl #2
 sub x10, x6, #112
 str x10, [x2]
 str xzr, [x2, #8]
 mov x11, #1
 mov x12, #0
 stp x2, x7, [x10]
 stp x12, x11, [x10, #16]
 stp x12, x14, [x10, #32]
 stp x9, x12, [x10, #48]
 stp x6, x28, [x10, #64]
 stp x12, x12, [x10, #80]
 adr x13, @pad
 str x13, [x10, #96]
 mov x0, #1
 mov x1, x2
 {SLOT('s')}
 stp x0, x1, [x9]
 b @end
@pad: ldp x19, x20, [sp]
 ldp x21, x22, [sp, #16]
 ldp x23, x24, [sp, #32]
 ldp x25, x26, [sp, #48]
 ldp x27, x28, [sp, #64]
 add sp, sp, #112
 mov x16, x20
 bl $p
 ldr x11, [x19, #8]
 ldr x12, [x11]
 mov sp, x12
 ldr x13, [sp, #96]
 br x13
@end:""")

# a phrase call carries its operation number as a template constant (the movz): the bl field alone would make 80 of them identical
ENDS_OPS = "reply_text reply_json reply_empty reply_error reply_json_in redirect must_have_field add_to update_end remove_held set_field set_field_named increase decrease find_one_end find_all_end".split()   # after these the group itself ends the phrase when the run loop says a reply was sent (rt_done), by a jump to the end of the phrase
def phrase_group(op):
    o = abi.OPS[abi.OP_INDEX[op]]
    roles = ROLES.get(op, "T" * o.nstr)
    assert len(roles) == o.nstr, op
    mode = "slot" if "S" in roles or op in PAIR_END or op in HOLD_BACK else "push" if op.startswith("v_") else "flag" if op.startswith("c_") else "drop"
    post = o.pops <= 1                      # arguments go to the free frame area one after the other (post-increment); with more pops they are placed by offset (the pops come last argument first)
    words, code = [], [f"movz w17, #{abi.OP_INDEX[op]}"]
    if not post: code.append("mov x16, x20")
    for i in reversed(range(o.pops)):
        code.append(f"{POP()}\n " + (f"stp x0, x1, [x20], #16" if post else f"stp x0, x1, [x20, #{16 * i}]"))
    k = o.pops
    if "T" in roles: code.append("mov x0, #2")
    for i, r in enumerate(roles):
        dest = "[x20], #16" if post else f"[x20, #{16 * k}]"
        if r == "T":
            words.append(W(f"t{i}", "text", i)); code.append(f"adr x1, #$t{i}\n stp x0, x1, {dest}"); k += 1
        elif r == "H":
            words.append(W(f"h{i}", "slotq", i)); code.append(f"ldr q0, [x28, #$h{i}]\n str q0, {dest}"); k += 1
        else:
            words.append(W(f"s{i}", "slotq", i))
    if op in PAIR_END: words.append(W("s9", "pslot", None))
    words.append(W("p", "phr"))
    if post: code.append(f"sub x16, x20, #{16 * k}" if k else "mov x16, x20")
    elif k: code.append(f"add x20, x20, #{16 * k}")
    code.append(CALL("p"))
    if k: code.append(f"sub x20, x20, #{16 * k}")
    if mode == "drop": code.append("sub x27, x27, #16")
    elif mode == "flag": code.append(f"{POP()}\n cmp x1, #0\n cset x26, ne")
    elif mode == "slot": code.append("ldr q0, [x27, #-16]!\n str q0, [x28, #$%s%d]" % (("s", roles.index("S")) if "S" in roles else ("h", roles.index("H")) if op in HOLD_BACK else ("s", 9)))
    if op == "remove_held": code.append("movi v0.2d, #0\n str q0, [x28, #$h0]")          # the held row is gone: its name is held as the missing value again
    if op in ENDS_OPS:
        words += [W("rd", "rtd"), W("e", "endj")]
        code.append(f"{SLOT('rd')}\n ldr x1, [x9, #8]\n cbz x1, @n\n {JUMP('e')}\n@n:")
    mk(op, words, "\n".join(code), trap=False)

for _op in PHRASE_OPS + FRAME_OPS:
    phrase_group(_op)

KIND = {}
for o in abi.OPS:
    KIND[o.name] = "unresolved" if o.name in UNRESOLVED else "phrase" if o.name in PHRASE_OPS + FRAME_OPS else "direct"
    if KIND[o.name] == "direct":
        assert o.name in GROUPS, f"no group for {o.name}"


# ---- assemble every group with the assembler written in Neno (asmneno.py), zero the data words
def assemble():
    res = {}
    got = asmneno.code([(t, loop) for t, _, loop in GROUPS.values()])
    for (n, (t, wl, loop)), (raw, at) in zip(GROUPS.items(), got):
        raw = bytearray(raw)
        offs = []
        for i, (w, kind, si) in enumerate(wl):
            encs = [(ENC[kind], w)]
            for enc, _ in encs:
                mk_ = marker(enc if enc != "lo16" and enc != "hi16" else enc, i)
                pos = [j for j in range(0, len(raw), 4) if field_at(enc, struct.unpack_from("<I", raw, j)[0]) == mk_]
                assert pos, (n, w, enc)
                for p in pos:
                    word = struct.unpack_from("<I", raw, p)[0] & ~MASK[enc]
                    raw[p:p + 4] = struct.pack("<I", word)
                    offs.append((p, kind, si, enc))
        res[n] = [bytes(raw), offs, at]
    return res

if os.environ.get("NENO_SEED_PIECES"):      # only while asmneno.py builds the assembler itself
    GROUPS.clear(); GROUPS.update({n: (t, [tuple(w) for w in wl], loop) for n, (t, wl, loop) in asmneno.seed()["pieces"].items()})
BUILT = assemble()
BYTES = {n: v[0] for n, v in BUILT.items()}


def match(a, aoffs, b, boffs):
    """True when `a` (its fields wild) can begin `b` (its fields wild)."""
    if len(a) > len(b): return False
    wild = {}
    for p, _, _, enc in aoffs + boffs:
        wild[p] = wild.get(p, 0) | MASK[enc]
    return all(((struct.unpack_from("<I", a, i)[0] ^ struct.unpack_from("<I", b, i)[0]) & ~wild.get(i, 0)) == 0 for i in range(0, len(a), 4))


def selftest():
    ops = [n for n in BUILT if n not in ("goto", "end_of_body") and not n.endswith("@test")]
    bad = [(a, b) for a, b in itertools.permutations(ops, 2) if match(BUILT[a][0], BUILT[a][1], BUILT[b][0], BUILT[b][1])]
    print("selftest: groups", len(ops), "pairs where one group can begin another:", bad[:10] or "none")
    return 1 if bad else 0


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "table"
    if cmd == "table":
        print("op\tkind\tbytes")
        k = {"direct": 0, "phrase": 0, "unresolved": 0}
        for o in abi.OPS:
            k[KIND[o.name]] += 1
            print(f"{o.name}\t{KIND[o.name]}\t{len(BYTES[o.name]) if o.name in BYTES else 0}")
        print("# totals", k, "ops", len(abi.OPS))
        for n, why in UNRESOLVED.items():
            print("# unresolved", n, why)
    elif cmd == "selftest":
        sys.exit(selftest())
