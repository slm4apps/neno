#!/usr/bin/env python3
"""Neno 0.2, target linux-x86 (x86-64 Linux): the same 154 operations as groups.py, with the same names, roles and string order, as FIXED x86-64 instruction groups.
Registers (same jobs as groups.py): r15 value stack (x27), r14 frame (x28), r13 flag (x26), r12 memory top (x25), rbx memory end (x24), rbp / r10 pending chain join (x22 / x23),
  r9 free frame area (x20), r8 base of the call being built (x21), rsi callee frame base at a call (x16), r11d the operation number of a phrase call (x17 template constant).
  Scratch: rax rcx rdx rsi rdi r11 (x0 x1 x2 x3 x4 x5). Value = 16 bytes (tag, value), as in groups.py.
Frame of a phrase on the machine stack (the same offsets as groups.py): 0 caller frame, 16 memory top, 24 x20, 32 x21, 40 x22, 48 x23, 56 program level names (base | count << 32); the return address is above it.
A group = `jmp short S`, `int3` (the one error exit), then the code; a group that cannot fail has neither. A data word is a 32 bit FIELD (zero in the model's output): a frame slot offset (disp),
an immediate (imm32), or a distance relative to the end of the field (rel32: rip relative addresses, call and jmp rel32). The linker fills it from the unit's string list; it lays nothing else.
Usage: groups_x86.py table | selftest"""
import re, sys, struct, itertools
from pathlib import Path
sys.path[:0] = [str(Path(__file__).resolve().parents[1] / "assemble"), str(Path(__file__).resolve().parent)]
import abi, groups as A      # groups.py is frozen: only its tables (roles, op lists) are read here
import asmneno

TARGET = "linux-x86"
ENC = {"slotq": "dispq", "pslot": "dispq", "slot": "disp", "hid": "disp", "ifslot": "disp", "rt": "disp", "rtd": "disp", "size": "imm32", "gbase": "imm32", "gcount": "imm32",
       "numd": "rel32", "text": "rel32", "phrase": "rel32", "hnd": "rel32", "phrb": "rel32", "endj": "rel32", "blk": "rel32", "cold": "rel32", "cold2": "rel32", "phr": "rel32"}
BRK = b"\xcc"            # what a missing phrase points to in a test blob (int3)
ROLES, PHRASE_OPS, PAIR_END, HOLD_BACK, FRAME_OPS, ENDS_OPS, UNRESOLVED = A.ROLES, A.PHRASE_OPS, A.PAIR_END, A.HOLD_BACK, A.FRAME_OPS, A.ENDS_OPS, A.UNRESOLVED

X0, X1, X2, X3, X4, X5 = "rax", "rcx", "rdx", "rsi", "rdi", "r11"
PUSH = "mov [r15], rax\n mov [r15+8], rcx\n add r15, 16"
def POP(a="rax", b="rcx"): return f"sub r15, 16\n mov {a}, [r15]\n mov {b}, [r15+8]"
def SLOT(w, r="r11"): return f"lea {r}, [r14+${w}]"
FOLD = "and r13, rbp\n or r13, r10\n mov ebp, 1\n xor r10d, r10d"
def JUMP(w): return f".byte 0xe9\n .long ${w}"
def CALL(w): return f".byte 0xe8\n .long ${w}"
def NUM(w, r="rcx"): return f"mov {r}, [rip+${w}]"
def COLD(w, *pairs, kinds=False):
    """call the Neno phrase at distance w; arguments are register pairs (tag, value); the answer is left on the value stack. kinds: one more argument, 4 * tag of the first + tag of the second"""
    out = []
    for i, (a, b) in enumerate(pairs): out.append(f"mov [r9+{16 * i}], {a}\n mov [r9+{16 * i + 8}], {b}")
    n = len(pairs)
    if kinds: out.append(f"lea rdi, [rax+rdx*4]\n mov qword ptr [r9+{16 * n}], 1\n mov [r9+{16 * n + 8}], rdi"); n += 1
    out.append(f"mov rsi, r9\n add r9, {16 * n}\n{CALL(w)}\n sub r9, {16 * n}")
    return "\n ".join(out)

GROUPS = {}
def mk(name, words, code, loop=None, trap=None):
    trap = ("@trap" in code) if trap is None else trap
    ph = {w: 0x3A000000 + i for i, (w, kind, _) in enumerate(words)}
    code = re.sub(r"\$(\w+)", lambda m: str(ph[m[1]]), code)
    body = ["jmp @S", "@trap: int3", "@S:"] if trap else []
    code = "\n".join(x.strip() for x in code.strip().split("\n"))
    pre = "G_" + re.sub(r"\W", "_", name)
    GROUPS[name] = (re.sub(r"@(\w+)", lambda m: f"{pre}_{m[1]}", "\n".join(body + [code])), words, loop and f"{pre}_{loop}")
W = lambda w, kind, i=None: (w, kind, i)

# ---- values
mk("v_str", [W("t", "text", 0)], f"lea rcx, [rip+$t]\n mov eax, 2\n {PUSH}")
mk("v_num", [W("n", "numd", 0)], f"{NUM('n')}\n mov eax, 1\n {PUSH}")
mk("v_held", [W("s", "slotq", 0)], "movups xmm0, [r14+$s]\n movups [r15], xmm0\n add r15, 16")
mk("remember_as", [W("s", "slotq", 0)], "sub r15, 16\n movups xmm0, [r15]\n movups [r14+$s], xmm0")
mk("v_length", [W("c", "cold")], f"""{POP()}
 cmp rax, 1
 jne @a
 {COLD('c', ('rax', 'rcx'))}
 {POP()}
@a: cmp rax, 2
 jne @z
 mov rcx, [rcx]
@z: mov eax, 1
 {PUSH}""")
mk("v_byte_at", [W("s", "slot", 0), W("c", "cold")], f"""{POP()}
 {SLOT('s', 'rdi')}
 mov rdx, [rdi]
 mov rsi, [rdi+8]
 cmp rdx, 2
 jne @k
 cmp rax, 1
 jne @k
 mov rdi, [rsi]
 cmp rcx, rdi
 jae @k
 movzx ecx, byte ptr [rsi+rcx+8]
 mov eax, 1
 {PUSH}
 jmp @e
@k: {COLD('c', ('rdx', 'rsi'), ('rax', 'rcx'), kinds=True)}
@e:""")
mk("v_dot_sum", [W("a", "slot", 0), W("b", "slot", 1)], f"""push r8
 push r9
 {POP()}
 {POP('rdx', 'rsi')}
 {POP('rdi', 'r8')}
 cmp rax, 1
 jne @trap
 cmp rdx, 1
 jne @trap
 cmp rdi, 1
 jne @trap
 {SLOT('a', 'r11')}
 mov r9, [r11]
 mov r11, [r11+8]
 cmp r9, 2
 jne @trap
 {SLOT('b', 'rdi')}
 mov rax, [rdi]
 mov rdi, [rdi+8]
 cmp rax, 2
 jne @trap
 mov rax, [r11]
 sub rax, rsi
 jb @trap
 shr rax, 1
 cmp r8, rax
 ja @trap
 mov rax, [rdi]
 sub rax, rcx
 jb @trap
 shr rax, 2
 cmp r8, rax
 ja @trap
 lea r11, [r11+rsi+8]
 lea rdi, [rdi+rcx+8]
 xor ecx, ecx
 test r8, r8
 jz @d
@l: movzx edx, byte ptr [r11]
 movzx esi, byte ptr [r11+1]
 shl rsi, 8
 or rdx, rsi
 shl rdx, 48
 sar rdx, 48
 mov esi, [rdi]
 shl rsi, 32
 sar rsi, 32
 imul rdx, rsi
 add rcx, rdx
 add r11, 2
 add rdi, 4
 dec r8
 jnz @l
@d: pop r9
 pop r8
 mov eax, 1
 {PUSH}""")

mk("put_byte", [W("s", "slot", 0)], f"""{POP()}
 {POP('rdx', 'rsi')}
 {SLOT('s')}
 mov rdi, [r11]
 mov r11, [r11+8]
 cmp rax, 1
 jne @trap
 cmp rdx, 1
 jne @trap
 cmp rdi, 2
 jne @trap
 cmp rcx, [r11]
 jae @trap
 cmp rsi, 255
 ja @trap
 mov [r11+rcx+8], sil""")
# More memory, as in groups.py: rbx is the end of the OPENED part. The main area opens whole steps of 1 MB (mprotect, call 10); a separate work area has a fixed end: its machine stack lies in the
# reserved range, above 4 GB, the main one at a fixed low address. The end of the range stands at 0x10800110 (elfwrite.py, frame page). Memory above r12 is always zero. Keeps rcx, rdx, rsi, rdi.
GROW = """ cmp r12, rbx
 jbe @roomy
 mov rax, rsp
 shr rax, 32
 jnz @trap
 push rcx
 push rdx
 push rsi
 push rdi
 lea rsi, [r12+1048576]
 shr rsi, 20
 shl rsi, 20
 mov eax, 276824336
 cmp rsi, [rax]
 ja @trap
 mov rdi, rbx
 mov rbx, rsi
 sub rsi, rdi
 mov edx, 3
 mov eax, 10
 syscall
 test rax, rax
 jnz @trap
 pop rdi
 pop rsi
 pop rdx
 pop rcx
@roomy:
"""
HUGE = " mov rax, rcx\n shr rax, 47\n jnz @trap\n"
mk("make_buffer", [W("s", "slot", 0)], f"""{POP()}
 cmp rax, 1
 jne @trap
{HUGE} mov rdx, r12
 lea rsi, [rcx+23]
 and rsi, -16
 add r12, rsi
{GROW} mov [rdx], rcx
 mov rcx, rdx
 mov eax, 2
 {SLOT('s')}
 mov [r11], rax
 mov [r11+8], rcx""")
# copy N bytes from P of A to Q of B: pushed N, P, Q (Q on top). Ranges checked in both; overlap safe (backwards when the target is above the source). r8, r10, rbp are saved and used.
mk("copy_bytes", [W("a", "slot", 0), W("b", "slot", 1), W("c", "cold")], f"""{POP('rax', 'rcx')}
 {POP('rdx', 'rsi')}
 {POP('rdi', 'r11')}
 push r8
 push r10
 push rbp
 lea r8, [r14+$a]
 mov r10, [r8]
 mov rbp, [r8+8]
 cmp r10, 1
 jne @q
 mov [r15], rax
 mov [r15+8], rcx
 mov [r15+16], rdx
 mov [r15+24], rsi
 mov [r15+32], rdi
 mov [r15+40], r11
 add r15, 48
 {COLD('c', ('r10', 'rbp'))}
 {POP('r10', 'rbp')}
 sub r15, 48
 mov rax, [r15]
 mov rcx, [r15+8]
 mov rdx, [r15+16]
 mov rsi, [r15+24]
 mov rdi, [r15+32]
 mov r11, [r15+40]
@q: cmp rax, 1
 jne @trap
 cmp rdx, 1
 jne @trap
 cmp rdi, 1
 jne @trap
 cmp r10, 2
 jne @trap
 {SLOT('b', 'r8')}
 cmp qword ptr [r8], 2
 jne @trap
 mov r8, [r8+8]
 mov rax, [rbp]
 cmp r11, rax
 ja @trap
 sub rax, r11
 cmp rsi, rax
 ja @trap
 mov rax, [r8]
 cmp r11, rax
 ja @trap
 sub rax, r11
 cmp rcx, rax
 ja @trap
 lea rsi, [rbp+rsi+8]
 lea rdi, [r8+rcx+8]
 mov rcx, r11
 cmp rdi, rsi
 ja @k
 rep movsb
 jmp @e
@k: std
 lea rsi, [rsi+rcx-1]
 lea rdi, [rdi+rcx-1]
 rep movsb
 cld
@e: pop rbp
 pop r10
 pop r8""")

# ---- arithmetic: both whole numbers and no overflow stay in the group; anything else takes the cold path to a Neno phrase
def arith(name, op):
    mk(name, [W("s", "slot", 0), W("c", "cold")], f"""{POP()}
 {POP('rdx', 'rsi')}
 cmp rax, 1
 jne @k
 cmp rdx, 1
 jne @k
 {op}
 jmp @st
@k: {COLD('c', ('rdx', 'rsi'), ('rax', 'rcx'), kinds=True)}
 {POP('rax', 'r11')}
@st: {SLOT('s', 'rdx')}
 mov [rdx], rax
 mov [rdx+8], r11""", trap=False)
arith("plus_as", "mov r11, rsi\n add r11, rcx\n jo @k")
arith("minus_as", "mov r11, rsi\n sub r11, rcx\n jo @k")
arith("times_as", "mov r11, rsi\n imul r11, rcx\n jo @k")
arith("divided_by_as", "test rcx, rcx\n jz @k\n cmp rcx, -1\n je @k\n mov rax, rsi\n cqo\n idiv rcx\n test rdx, rdx\n jz @ok\n mov eax, 1\n mov edx, 1\n jmp @k\n@ok: mov r11, rax\n mov eax, 1")
arith("remainder_as", "test rcx, rcx\n jz @k\n cmp rcx, -1\n je @k\n mov rax, rsi\n cqo\n idiv rcx\n mov r11, rdx\n mov eax, 1")
arith("and_bits_as", "mov r11, rsi\n and r11, rcx")
arith("or_bits_as", "mov r11, rsi\n or r11, rcx")
arith("xor_bits_as", "mov r11, rsi\n xor r11, rcx")
arith("shl_as", "cmp rcx, 63\n ja @k\n mov r11, rsi\n shl r11, cl")
arith("shr_as", "cmp rcx, 63\n ja @k\n mov r11, rsi\n shr r11, cl")

# ---- conditions (flag in r13)
mk("c_missing", [], f"{POP()}\n xor r13d, r13d\n test rax, rax\n sete r13b")
mk("c_empty", [], f"{POP()}\n xor r13d, r13d\n cmp rax, 2\n jne @d\n cmp qword ptr [rcx], 0\n sete r13b\n@d:")
EQ = f"""{POP()}
 {POP('rdx', 'rsi')}
 xor r13d, r13d
 cmp rax, 1
 jne @t
 cmp rdx, 1
 jne @t
 cmp rcx, rsi
 sete r13b
 jmp @d
@t: cmp rax, 2
 jne @k
 cmp rdx, 2
 jne @k
 mov rdi, [rcx]
 add rcx, 8
 mov r11, [rsi]
 add rsi, 8
 cmp rdi, r11
 jne @d
 test rdi, rdi
 jz @h
@l: mov rax, [rcx]
 add rcx, 8
 cmp rax, [rsi]
 jne @d
 add rsi, 8
 sub rdi, 8
 ja @l
@h: mov r13d, 1
 jmp @d
@k: {COLD('c', ('rdx', 'rsi'), ('rax', 'rcx'), kinds=True)}
 {POP()}
 xor r13d, r13d
 test rcx, rcx
 setne r13b
@d:"""
mk("c_equal", [W("c", "cold")], EQ)
mk("c_not_equal", [W("c", "cold")], ".byte 0x0f, 0x1f, 0x40, 0x00\n" + EQ + "\n xor r13, 1")
for nm, cc in (("c_more", "g"), ("c_less", "l"), ("c_at_least", "ge"), ("c_at_most", "le")):
    mk(nm, [W("c", "cold")], f"""{POP()}
 {POP('rdx', 'rsi')}
 xor r13d, r13d
 cmp rax, 1
 jne @k
 cmp rdx, 1
 jne @k
 cmp rsi, rcx
 set{cc} r13b
 jmp @d
@k: {COLD('c', ('rdx', 'rsi'), ('rax', 'rcx'), kinds=True)}
 {POP()}
 xor r13d, r13d
 test rcx, rcx
 setne r13b
@d:""")
mk("c_and_next", [], "and rbp, r13")
mk("c_or_next", [], "mov rax, rbp\n and rax, r13\n or r10, rax\n mov ebp, 1")
mk("c_push", [], "mov [r15], r13\n mov qword ptr [r15+8], 0\n add r15, 16")
mk("c_and", [], f"{POP()}\n and r13, rax")
mk("c_or", [], f"{POP()}\n or r13, rax")

# ---- blocks (the linker lays a child unit right after the group that owns it and fills the block distance; the condition unit of repeat_while goes BEFORE its group)
mk("if_then", [W("f", "ifslot"), W("b", "blk")], f"""{FOLD}
 {SLOT('f', 'rax')}
 mov [rax], r13
 test r13, r13
 jnz @r
 {JUMP('b')}
@r:""")
mk("otherwise_then", [W("f", "ifslot"), W("b", "blk")], f"""{SLOT('f', 'rax')}
 cmp qword ptr [rax], 0
 je @r
 {JUMP('b')}
@r:""")
mk("repeat_while", [W("b", "blk")], f"""{FOLD}
 test r13, r13
 jnz @r
 {JUMP('b')}
@r:""")
mk("for_range", [W("s", "slot", 0), W("h", "hid"), W("b", "blk")], f"""{POP()}
 {POP('rdx', 'rsi')}
 cmp rax, 1
 jne @trap
 cmp rdx, 1
 jne @trap
 {SLOT('h', 'rdi')}
 dec rsi
 mov [rdi], rsi
 mov [rdi+16], rcx
@top: {SLOT('h', 'rdi')}
 mov rsi, [rdi]
 inc rsi
 mov [rdi], rsi
 cmp rsi, [rdi+16]
 jle @r
 {JUMP('b')}
@r: {SLOT('s', 'rdi')}
 mov qword ptr [rdi], 1
 mov [rdi+8], rsi""", loop="top")
mk("for_each_in", [W("s", "slot", 0), W("h", "hid"), W("b", "blk")], f"""{POP()}
 cmp rax, 2
 jne @trap
 {SLOT('h', 'rdi')}
 mov [rdi], rcx
 mov qword ptr [rdi+16], 0
@top: {SLOT('h', 'rdi')}
 mov rcx, [rdi]
 mov rsi, [rdi+16]
 cmp rsi, [rcx]
 jb @r
 {JUMP('b')}
@r: movzx eax, byte ptr [rcx+rsi+8]
 inc rsi
 mov [rdi+16], rsi
 {SLOT('s', 'rdx')}
 mov qword ptr [rdx], 1
 mov [rdx+8], rax""", loop="top")

# ---- phrases: entry and leave. d_start has its own entry bytes (ebp instead of rbp); the harness sets rsi (= the callee frame) and r9.
ENTRY = """sub rsp, 64
 mov [rsp], r14
 mov [rsp+16], r12
 mov [rsp+24], r9
 mov [rsp+32], r8
 mov [rsp+40], rbp
 mov [rsp+48], r10
 mov r14, rsi
 mov edx, $z
 add rdx, r14
 mov rcx, rdx
 sub rcx, r9
 jbe @d
 shr rcx, 3
 mov rdi, r9
 xor eax, eax
 rep stosq
@d: mov r9, rdx
 MOV22
 xor r10d, r10d
 mov esi, $gb
 mov edi, $gn
 mov r11, rdi
 shl r11, 32
 or r11, rsi
 mov [rsp+56], r11
 mov rdx, [rsp]
 add rdx, rsi
 lea r11, [r14+rsi]
 add rdi, rdx
@m: cmp rdx, rdi
 jae @e
 movups xmm0, [rdx]
 movups [r11], xmm0
 add rdx, 16
 add r11, 16
 jmp @m
@e:"""
ENTRYW = [W("z", "size"), W("gb", "gbase"), W("gn", "gcount")]
mk("d_define", ENTRYW, ENTRY.replace("MOV22", "mov rbp, 1"))
mk("d_start", ENTRYW, ENTRY.replace("MOV22", "mov ebp, 1"))
mk("d_param", [], "nop")
mk("d_said", [], ".byte 0x66, 0x90")
mk("reserved_139", [], ".byte 0x0f, 0x1f, 0x00")
LEAVE = """mov r11, [rsp+56]
 mov rsi, r11
 shr rsi, 32
 jz @gk
 mov r11d, r11d
 mov rdx, [rsp]
 add rdx, r11
 lea rdi, [r14+r11]
 add rsi, rdi
@gl: movups xmm0, [rdi]
 add rdi, 16
 movups [rdx], xmm0
 add rdx, 16
 cmp rdi, rsi
 jb @gl
@gk: mov rax, [r15-16]
 mov rcx, [r15-8]
 mov rdx, [rsp+16]
 cmp rax, 2
 jne @b
 cmp rcx, rdx
 jb @b
 mov rsi, [rcx]
 add rsi, 23
 and rsi, -16
 mov rdi, rdx
 lea r11, [rdx+rsi]
 cmp rcx, rdx
 mov [r15-8], rdx
 je @c
@a: mov rax, [rcx]
 add rcx, 8
 mov [rdi], rax
 add rdi, 8
 cmp rdi, r11
 jb @a
@c: mov rdx, r11
@b: mov rcx, r12
 sub rcx, rdx
 jbe @x
 mov rdi, rdx
 shr rcx, 3
 xor eax, eax
 rep stosq
@x: mov r12, rdx
 mov r14, [rsp]
 mov r9, [rsp+24]
 mov r8, [rsp+32]
 mov rbp, [rsp+40]
 mov r10, [rsp+48]
 add rsp, 64
 ret"""
mk("give_back", [], LEAVE)
mk("do_begin", [W("p", "phrase", 0)], "lea rax, [rip+$p]\n mov r8, r9\n mov [r9], rax\n add r9, 16")
mk("do_with", [], f"{POP()}\n mov [r9], rax\n mov [r9+8], rcx\n add r9, 16")
mk("do_end", [], "lea rsi, [r8+16]\n call qword ptr [r8]\n mov r9, r8\n sub r15, 16")
mk("do_end_as", [W("s", "slotq", 0)], "lea rsi, [r8+16]\n call qword ptr [r8]\n mov r9, r8\n movups xmm0, [r15-16]\n sub r15, 16\n movups [r14+$s], xmm0")

# ---- log: write(1, ...) of Linux x86-64 (number 1), then a newline
mk("log_pop", [W("c", "cold")], f"""{POP()}
 cmp rax, 1
 jne @a
 {COLD('c', ('rax', 'rcx'))}
 {POP()}
@a: xor edx, edx
 test rax, rax
 jz @w
 mov rdx, [rcx]
 add rcx, 8
@w: mov rsi, rcx
 mov edi, 1
 mov eax, 1
 syscall
 push 10
 mov rsi, rsp
 mov edx, 1
 mov edi, 1
 mov eax, 1
 syscall
 add rsp, 8""")
# ---- end the program (Linux x86-64 numbering: write 1, exit_group 231)
STOP = "cmp rax, 2\n jne @trap\n mov rdx, [rcx]\n lea rsi, [rcx+8]\n mov edi, 2\n mov eax, 1\n syscall"
mk("stop_with", [], f"{POP()}\n {STOP}\n mov edi, 1\n mov eax, 231\n syscall")
mk("fail_with", [], f"{POP()}\n {STOP}\n push 1\n pop rdi\n mov eax, 231\n syscall")
mk("stop_with_status", [], f"""{POP('r8', 'r10')}
 {POP()}
 {STOP}
 mov edi, 1
 cmp r8, 1
 jne @e
 lea rsi, [r10-1]
 cmp rsi, 254
 cmovbe rdi, r10
@e: mov eax, 231
 syscall""")
# ---- system call (Linux x86-64: number in rax, arguments rdi rsi rdx r10 r8 r9; r8 r9 r10 are saved and restored here)
mk("sys_begin", [W("n", "numd", 0)], f"mov r8, r9\n {NUM('n', 'rax')}\n mov [r9], rax\n add r9, 16")
mk("sys_with", [], f"{POP('rdx', 'rsi')}\n mov [r9], rdx\n mov [r9+8], rsi\n add r9, 16")
SYS = "push r8\n push r9\n push r10\n mov r11, r8\n mov rax, [r11]\n" + "".join(f" mov {r}, [r11+{24 + 16 * j}]\n cmp qword ptr [r11+{16 + 16 * j}], 2\n jne @a{j}\n add {r}, 8\n@a{j}:\n" for j, r in enumerate(("rdi", "rsi", "rdx", "r10", "r8", "r9")))
mk("sys_end_as", [W("s", "slot", 0)], SYS + f""" syscall
 pop r10
 pop r9
 pop r8
 mov r9, r8
 mov rcx, rax
 mov eax, 1
 {SLOT('s')}
 mov [r11], rax
 mov [r11+8], rcx""")
# ---- task switch (frame of 88 bytes: 0 record (a new stack's landing pad), 8 rbx, 16 rbp, 24 r8, 32 r9, 40 r10, 48 r12, 56 r13, 64 r14, 72 r15, 80 continue address)
mk("make_stack", [W("s", "slot", 0)], f"""{POP()}
 cmp rax, 1
 jne @trap
 mov rdx, r12
 add r12, 16
{GROW} mov qword ptr [rdx], 0
 mov rcx, rdx
 mov eax, 1
 {SLOT('s')}
 mov [r11], rax
 mov [r11+8], rcx""")
SAVE = ("mov [rsp+8], rbx\n mov [rsp+16], rbp\n mov [rsp+24], r8\n mov [rsp+32], r9\n mov [rsp+40], r10\n mov [rsp+48], r12\n mov [rsp+56], r13\n mov [rsp+64], r14\n mov [rsp+72], r15")
REST = ("mov rbx, [rsp+8]\n mov rbp, [rsp+16]\n mov r8, [rsp+24]\n mov r9, [rsp+32]\n mov r10, [rsp+40]\n mov r12, [rsp+48]\n mov r13, [rsp+56]\n mov r14, [rsp+64]\n mov r15, [rsp+72]")
mk("switch_stack", [W("a", "slot", 0), W("b", "slot", 1)], f"""{SLOT('a', 'rax')}
 mov rax, [rax+8]
 {SLOT('b', 'rcx')}
 mov rcx, [rcx+8]
 mov [rcx+8], rax
 sub rsp, 88
 {SAVE}
 lea rdx, [rip+@c]
 mov [rsp+80], rdx
 mov [rax], rsp
 mov rsp, [rcx]
 jmp qword ptr [rsp+80]
@c: {REST}
 add rsp, 88""")
mk("goto", [W("b", "blk")], JUMP("b"), trap=False)
mk("end_of_body", [], "xor eax, eax\n xor ecx, ecx\n" + PUSH + "\n" + LEAVE)

# ---- the ops that were open: program level names, handlers, rows, background runs, a stack that runs a phrase
mk("d_remember", [W("t", "text", 0), W("s", "slotq", 1), W("c", "cold")], f"""lea rcx, [rip+$t]
 mov eax, 2
 {COLD('c', ('rax', 'rcx'))}
 sub r15, 16
 movups xmm0, [r15]
 movups [r14+$s], xmm0""")
mk("d_buffer", [W("n", "numd", 0), W("s", "slot", 1)], f"""{NUM('n')}
{HUGE} mov rdx, r12
 lea rsi, [rcx+23]
 and rsi, -16
 add r12, rsi
{GROW} mov [rdx], rcx
 mov eax, 2
 {SLOT('s')}
 mov [r11], rax
 mov [r11+8], rdx""")
def handler_group(op, kind, texts):
    words = [W(n, "text", i) for i, n in enumerate(texts)] + [W("h", "hnd"), W("r", "rt")]
    code = ["mov rdx, r12", "add r12, 48", *GROW.strip().split("\n"), f"mov qword ptr [rdx+8], {kind}", "mov qword ptr [rdx+16], 0", "mov qword ptr [rdx+24], 0"]
    for i, n in enumerate(texts):
        code += [f"lea rsi, [rip+${n}]", f"mov [rdx+{16 + 8 * i}], rsi"]
    code += ["lea rsi, [rip+$h]", "mov [rdx+32], rsi", SLOT("r", "rax"), "mov rdi, [rax+8]", "test rdi, rdi", "jz @f", "mov rsi, [rdi]", "mov [rdx], rsi", "mov [rdi], rdx", "jmp @g",
             "@f: mov [rdx], rdx", "@g: mov qword ptr [rax], 1", "mov [rax+8], rdx"]
    mk(op, words, "\n".join(code))
handler_group("d_route", 1, ["m", "p"]); handler_group("d_before_all", 2, []); handler_group("d_before_path", 3, ["p"]); handler_group("d_on_error", 4, [])
mk("for_each", [W("s", "slot", 0), W("l", "slot", 1), W("h", "hid"), W("b", "blk"), W("c", "cold"), W("d", "cold2")], f"""{SLOT('l', 'rdx')}
 mov rax, [rdx]
 mov rcx, [rdx+8]
 cmp rax, 2
 je @k
 {JUMP('b')}
@k: {SLOT('h', 'rdx')}
 mov [rdx], rax
 mov [rdx+8], rcx
 mov qword ptr [rdx+16], 1
 mov qword ptr [rdx+24], 0
@top: {SLOT('h', 'rdx')}
 mov rax, [rdx]
 mov rcx, [rdx+8]
 mov rsi, [rdx+24]
 mov rdx, [rdx+16]
 {COLD('c', ('rax', 'rcx'), ('rdx', 'rsi'))}
 {POP()}
 {SLOT('h', 'rdx')}
 mov [rdx+32], rax
 mov [rdx+40], rcx
 test rcx, rcx
 jz @e
 mov rax, [rdx]
 mov rcx, [rdx+8]
 mov rsi, [rdx+24]
 mov rdx, [rdx+16]
 {COLD('d', ('rax', 'rcx'), ('rdx', 'rsi'))}
 {POP()}
 {SLOT('s', 'rdx')}
 mov [rdx], rax
 mov [rdx+8], rcx
 {SLOT('h', 'rdx')}
 mov rax, [rdx+40]
 mov [rdx+24], rax
 jmp @x
@e: {JUMP('b')}
@x:""", loop="top")
mk("make_stack_for", [W("p", "phrb", 0), W("s", "slot", 1)], f"""{POP()}
 cmp rax, 1
 jne @trap
 mov rdx, r12
 lea rsi, [rcx+15]
 and rsi, -16
 add r12, rsi
 add r12, 16
{GROW} lea rdi, [rdx+16]
 mov r11, rsi
 shr r11, 3
 and r11, -16
 lea rax, [rdi+r11]
 lea rcx, [rax+r11]
 lea rsi, [rdi+rsi]
 lea rdi, [rdi+r11*4]
 lea r11, [rax-88]
 mov [rdx], r11
 mov qword ptr [rdx+8], 0
 mov [r11], rdx
 mov [r11+8], rsi
 mov qword ptr [r11+16], 1
 mov qword ptr [r11+24], 0
 mov [r11+32], rcx
 mov qword ptr [r11+40], 0
 mov [r11+48], rdi
 mov qword ptr [r11+56], 0
 mov [r11+64], r14
 mov [r11+72], rax
 lea rsi, [rip+@pad]
 mov [r11+80], rsi
 mov eax, 1
 mov rcx, rdx
 {SLOT('s')}
 mov [r11], rax
 mov [r11+8], rcx
 jmp @end
@pad: mov rax, [rsp]
 {REST}
 add rsp, 88
 push rax
 mov rsi, r9
 {CALL('p')}
 pop rax
 mov rcx, [rax+8]
 mov rsp, [rcx]
 jmp qword ptr [rsp+80]
@end:""")

# ---- phrase-call groups (same roles as groups.py): pops become the first arguments, then one argument per T (text) or H (held value) string; S strings take the answer
def phrase_group(op):
    o = abi.OPS[abi.OP_INDEX[op]]
    roles = ROLES.get(op, "T" * o.nstr)
    assert len(roles) == o.nstr, op
    mode = "slot" if "S" in roles or op in PAIR_END or op in HOLD_BACK else "push" if op.startswith("v_") else "flag" if op.startswith("c_") else "drop"
    words, code = [], [f"mov r11d, {abi.OP_INDEX[op]}", "mov rsi, r9"]
    for i in reversed(range(o.pops)):
        code.append(f"{POP()}\n mov [r9+{16 * i}], rax\n mov [r9+{16 * i + 8}], rcx")
    k = o.pops
    if "T" in roles: code.append("mov eax, 2")
    for i, r in enumerate(roles):
        if r == "T":
            words.append(W(f"t{i}", "text", i)); code.append(f"lea rcx, [rip+$t{i}]\n mov [r9+{16 * k}], rax\n mov [r9+{16 * k + 8}], rcx"); k += 1
        elif r == "H":
            words.append(W(f"h{i}", "slotq", i)); code.append(f"movups xmm0, [r14+$h{i}]\n movups [r9+{16 * k}], xmm0"); k += 1
        else:
            words.append(W(f"s{i}", "slotq", i))
    if op in PAIR_END: words.append(W("s9", "pslot", None))
    words.append(W("p", "phr"))
    if k: code.append(f"add r9, {16 * k}")
    code.append(CALL("p"))
    if k: code.append(f"sub r9, {16 * k}")
    if mode == "drop": code.append("sub r15, 16")
    elif mode == "flag": code.append(f"{POP()}\n xor r13d, r13d\n test rcx, rcx\n setne r13b")
    elif mode == "slot": code.append("sub r15, 16\n movups xmm0, [r15]\n movups [r14+$%s%d], xmm0" % (("s", roles.index("S")) if "S" in roles else ("h", roles.index("H")) if op in HOLD_BACK else ("s", 9)))
    if op == "remove_held": code.append("xorps xmm0, xmm0\n movups [r14+$h0], xmm0")
    if op in ENDS_OPS:
        words += [W("rd", "rtd"), W("e", "endj")]
        code.append(f"{SLOT('rd', 'rax')}\n cmp qword ptr [rax+8], 0\n je @n\n {JUMP('e')}\n@n:")
    mk(op, words, "\n".join(code), trap=False)

for _op in PHRASE_OPS + FRAME_OPS:
    phrase_group(_op)

KIND = {}
for o in abi.OPS:
    KIND[o.name] = "unresolved" if o.name in UNRESOLVED else "phrase" if o.name in PHRASE_OPS + FRAME_OPS else "direct"
    if KIND[o.name] == "direct":
        assert o.name in GROUPS, f"no group for {o.name}"

# ---- assemble every group with the assembler written in Neno (asmneno.py), zero the fields (found by their marker value)
def assemble():
    res = {}
    got = asmneno.code([(t, loop) for t, _, loop in GROUPS.values()], "x86")
    for (n, (t, wl, loop)), (raw, at) in zip(GROUPS.items(), got):
        raw = bytearray(raw)
        offs = []
        for i, (w, kind, si) in enumerate(wl):
            mk_ = struct.pack("<I", 0x3A000000 + i)
            pos = [j for j in range(len(raw) - 3) if raw[j:j + 4] == mk_]
            assert pos, (n, w)
            for p in pos:
                raw[p:p + 4] = b"\0\0\0\0"
                offs.append((p, kind, si, ENC[kind]))
        res[n] = [bytes(raw), offs, at]
    return res

BUILT = assemble()
BYTES = {n: v[0] for n, v in BUILT.items()}
MASK = {"disp": 0xFFFFFFFF, "dispq": 0xFFFFFFFF, "imm32": 0xFFFFFFFF, "rel32": 0xFFFFFFFF}

def match(a, aoffs, b, boffs):
    """True when group bytes `a` (fields wild) can begin `b` (fields wild)"""
    if len(a) > len(b): return False
    wild = set()
    for p, _, _, _ in aoffs + boffs:
        wild.update(range(p, p + 4))
    return all(a[i] == b[i] or i in wild for i in range(len(a)))

def selftest():
    ops = [n for n in BUILT if n not in ("goto", "end_of_body")]
    bad = [(a, b) for a, b in itertools.permutations(ops, 2) if match(BUILT[a][0], BUILT[a][1], BUILT[b][0], BUILT[b][1])]
    print("selftest: groups", len(ops), "pairs where one group can begin another:", bad[:10] or "none")
    return 1 if bad else 0

def decode_index():
    """first 2 bytes -> names of the groups (not goto, end_of_body) that can begin with them; the first bytes of a group never hold a field (checked)"""
    idx = {}
    for n, (b, offs, _) in BUILT.items():
        if n in ("goto", "end_of_body"): continue
        key = b[:2]
        idx.setdefault(key, []).append(n)
    return idx

if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "table"
    if cmd == "table":
        print("op\tkind\tbytes")
        k = {"direct": 0, "phrase": 0, "unresolved": 0}
        for o in abi.OPS:
            k[KIND[o.name]] += 1
            print(f"{o.name}\t{KIND[o.name]}\t{len(BYTES[o.name]) if o.name in BYTES else 0}")
        print("# totals", k, "ops", len(abi.OPS))
    elif cmd == "selftest":
        sys.exit(selftest())
