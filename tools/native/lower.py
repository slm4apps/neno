"""Proof: compile Neno phrases to machine code, one FIXED instruction group per sentence part. No routine is called: every `bl` goes to a Neno phrase.
Value = 16 bytes (tag, value): tag 0 missing, 1 whole number, 2 bytes (address of {length, bytes}). x28 frame, x27 value stack, x25 memory top.
Only data words (after `ldr lit`) differ between two uses of a group: name slot, number, text address, distance. The linker fills those."""
import re, sys, collections
SRC = sys.argv[1]; ROOTS = sys.argv[2].split("|"); OUT = sys.argv[3]
ph, cur = {}, None
for f in ("bytes", "crypto", "text", "login"):
    for l in open(f"{SRC}/{f}.neno"):
        m = re.match(r'define "([^"]+)"(?: said as "[^"]*")?(?: taking (.*))?$', l.rstrip())
        if m: cur = m[1]; ph[cur] = ([x for x in re.split(r", | and ", m[2] or "") if x], []); continue
        if l[:1] not in " \n#": cur = None
        if cur and l.strip() and l.strip()[0] != "#": ph[cur][1].append((len(l) - len(l.lstrip()), l.strip()))
o, lab, texts, used = [], [0], {}, collections.Counter()
def L(): lab[0] += 1; return f"L{lab[0]}"
def e(s): o.extend("    " + x.strip() for x in s.strip().split("\n"))
def lit(reg, val):                                   # fixed: load the data word that follows
    a = L(); b = L(); e(f"ldr {reg}, {a}\n b {b}"); o.append("    .p2align 3"); o.append(f"{a}: .quad {val}"); o.append(f"{b}:")
PUSH, POP = "stp x0, x1, [x27], #16", "ldp x0, x1, [x27, #-16]!"
class C:
    def __init__(s, name): s.slots = {}; s.id = "P" + re.sub(r"\W", "_", name)
    def slot(s, n): return s.slots.setdefault(n, len(s.slots) * 16)
    def name(s, n):
        used["name"] += 1
        if n not in s.slots: raise SystemExit(f"unknown name {n!r}")
        lit("x9", s.slot(n)); e(f"add x9, x28, x9\n ldp x0, x1, [x9]\n {PUSH}")
    def store(s, n): used["store"] += 1; lit("x9", s.slot(n)); e(f"{POP}\n add x9, x28, x9\n stp x0, x1, [x9]")
    def num(s, t): used["number"] += 1; lit("x1", int(t, 0)); e(f"mov x0, #1\n {PUSH}")
    def val(s, t):
        t = t.strip(); t = t[4:] if t.startswith("the ") else t
        m = re.match(r"byte at (.+?) of (?:the )?(\S+)$", t)
        if m:
            used["byte at"] += 1; s.val(m[2]); s.val(m[1])
            e(f"ldp x2, x3, [x27, #-16]!\n {POP}\n cmp x2, #1\n ccmp x0, #2, #0, eq\n b.ne trap\n ldr x4, [x1]\n cmp x3, x4\n b.hs trap\n add x1, x1, #8\n ldrb w1, [x1, x3]\n mov x0, #1\n {PUSH}"); return
        m = re.match(r"length of (.+)$", t)
        if m: used["length"] += 1; s.val(m[1]); e(f"{POP}\n cmp x0, #2\n b.ne trap\n ldr x1, [x1]\n mov x0, #1\n {PUSH}"); return
        if t == "unset": e(f"mov x0, #0\n mov x1, #0\n {PUSH}"); return
        if re.fullmatch(r"0x[0-9A-Fa-f]+|\d+", t): s.num(t); return
        if t[0] == '"':
            used["text"] += 1; k = L(); o.append(f"{k}: adr x9, {k}"); lit("x1", texts.setdefault(t[1:-1], f"T{len(texts)}") + f" - {k}"); e(f"add x1, x1, x9\n mov x0, #2\n {PUSH}"); return
        s.name(t)
    def cond(s, t):                                  # leaves 1/0 in x26
        m = re.match(r"(.+) is missing$", t)
        if m: used["is missing"] += 1; s.val(m[1]); e(f"{POP}\n cmp x0, #0\n cset x26, eq"); return
        m = re.match(r"(.+?) is (more than|less than|at least|at most|not)? ?(.+)$", t)
        used["test"] += 1; s.val(m[1]); s.val(m[3]); cc = {"more than": "gt", "less than": "lt", "at least": "ge", "at most": "le", "not": "ne", None: "eq"}[m[2]]
        e(f"ldp x2, x3, [x27, #-16]!\n {POP}\n cmp x0, #1\n ccmp x2, #1, #0, eq\n b.ne trap\n cmp x1, x3\n cset x26, {cc}")
    def jump(s, target, cond):                       # fixed: distance from a data word
        a = L(); b = L(); k = L()
        if cond: e(f"cbnz x26, {b}")
        o.append(f"{k}: adr x9, {k}"); e(f"ldr x10, {a}\n add x9, x9, x10\n br x9"); o.append("    .p2align 3"); o.append(f"{a}: .quad {target} - {k}"); o.append(f"{b}:")
    def line(s, t):
        m = re.match(r"if (.+?), (.+)$", t)
        if m: en = L(); s.cond(m[1]); s.jump(en, 1); s.line(m[2]); o.append(f"{en}:"); return
        m = re.match(r"calculate (.+) as (\w+)$", t)
        if m:
            n = re.match(r"(.+?) (plus|minus|times|divided by|shifted left by|shifted right by|and bits|or bits|xor bits) (.+)$", m[1]); used[n[2]] += 1
            s.val(n[1]); s.val(n[3])
            op = {"plus": "adds x1, x1, x3\n b.vs trap", "minus": "subs x1, x1, x3\n b.vs trap", "times": "smulh x4, x1, x3\n mul x1, x1, x3\n cmp x4, x1, asr #63\n b.ne trap", "shifted left by": "lsl x1, x1, x3", "shifted right by": "lsr x1, x1, x3", "and bits": "and x1, x1, x3", "or bits": "orr x1, x1, x3", "xor bits": "eor x1, x1, x3"}[n[2]]
            e(f"ldp x2, x3, [x27, #-16]!\n {POP}\n cmp x0, #1\n ccmp x2, #1, #0, eq\n b.ne trap\n {op}\n {PUSH}"); s.store(m[2]); return
        m = re.match(r"remember (.+) as (\w+)$", t)
        if m: s.val(m[1]); s.store(m[2]); return
        m = re.match(r"make a buffer of (.+) bytes as (\w+)$", t)
        if m:
            used["buffer"] += 1; s.val(m[1]); a = L(); b = L()
            e(f"{POP}\n cmp x0, #1\n b.ne trap\n mov x2, x25\n add x3, x1, #23\n and x3, x3, #-16\n add x25, x25, x3\n cmp x25, x24\n b.hi trap\n str x1, [x2]\n add x4, x2, #8")
            o.append(f"{a}:"); e(f"cmp x4, x25\n b.hs {b}\n str xzr, [x4], #8\n b {a}"); o.append(f"{b}:"); e(f"mov x1, x2\n mov x0, #2\n {PUSH}"); s.store(m[2]); return
        m = re.match(r"put the byte (.+) at (.+?) of (?:the )?(\w+)$", t)
        if m:
            used["put byte"] += 1; s.val(m[1]); s.val(m[3]); s.val(m[2])
            e(f"ldp x4, x5, [x27, #-16]!\n ldp x2, x3, [x27, #-16]!\n {POP}\n cmp x0, #1\n ccmp x4, #1, #0, eq\n ccmp x2, #2, #0, eq\n b.ne trap\n ldr x6, [x3]\n cmp x5, x6\n b.hs trap\n add x3, x3, #8\n strb w1, [x3, x5]"); return
        m = re.match(r"copy (.+) bytes from (.+?) of (?:the )?(\w+) to (.+?) of (?:the )?(\w+)$", t)
        if m:
            used["copy"] += 1; a = L(); b = L()
            for g in (3, 2, 5, 4, 1): s.val(m[g])
            e(f"ldp x0, x1, [x27, #-16]!\n ldp x2, x3, [x27, #-16]!\n ldp x4, x5, [x27, #-16]!\n ldp x6, x7, [x27, #-16]!\n ldp x8, x9, [x27, #-16]!\n cmp x0, #1\n ccmp x2, #1, #0, eq\n ccmp x4, #2, #0, eq\n ccmp x6, #1, #0, eq\n ccmp x8, #2, #0, eq\n b.ne trap\n ldr x10, [x9], #8\n ldr x11, [x5], #8\n add x12, x7, x1\n cmp x12, x10\n b.hi trap\n add x12, x3, x1\n cmp x12, x11\n b.hi trap\n add x9, x9, x7\n add x5, x5, x3")
            o.append(f"{a}:"); e(f"cbz x1, {b}\n ldrb w2, [x9], #1\n strb w2, [x5], #1\n sub x1, x1, #1\n b {a}"); o.append(f"{b}:"); return
        m = re.match(r'do "([^"]+)"(?: with (.+?))?(?: as (\w+))?$', t)
        if m:
            used["do"] += 1; args = [x for x in re.split(r", | and ", m[2] or "") if x]
            for x in args: s.val(x)
            assert len(args) == len(ph[m[1]][0]), t
            need(m[1]); tgt = "P" + re.sub(r"\W", "_", m[1]); a = L(); b = L(); k = L()
            o.append(f"{k}: adr x9, {k}"); e(f"ldr x10, {a}\n add x9, x9, x10\n b {b}"); o.append("    .p2align 3"); o.append(f"{a}: .quad {tgt} - {k}"); o.append(f"{b}:"); lit("x11", f"{s.id}_frame"); e("blr x9")
            if m[3]: s.store(m[3])
            else: e(POP)
            return
        m = re.match(r"give back (.+)$", t)
        if m: used["give back"] += 1; s.val(m[1]); s.leave(); return
        raise SystemExit("not handled: " + t)
    def leave(s):                                    # fixed: free this call's buffers; a buffer it gives back moves down to where they started
        a, b, c = L(), L(), L()
        e(f"ldp x0, x1, [x27, #-16]\n ldr x2, [sp, #16]\n cmp x0, #2\n b.ne {b}\n cmp x1, x2\n b.lo {b}\n ldr x3, [x1]\n add x3, x3, #23\n and x3, x3, #-16\n mov x4, x2\n add x5, x2, x3\n cmp x1, x2\n str x2, [x27, #-8]\n b.eq {c}")
        o.append(f"{a}:"); e(f"ldr x6, [x1], #8\n str x6, [x4], #8\n cmp x4, x5\n b.lo {a}"); o.append(f"{c}:"); e("mov x2, x5"); o.append(f"{b}:")
        e("mov x25, x2\n ldp x28, x30, [sp], #32\n ret")
    def block(s, ls):
        i = 0
        while i < len(ls):
            ind, t = ls[i]; j = i + 1
            while j < len(ls) and ls[j][0] > ind: j += 1
            kid = ls[i + 1:j]
            if not kid: s.line(t); i = j; continue
            if t.startswith("if "): en = L(); s.cond(t[3:]); s.jump(en, 1); s.block(kid); o.append(f"{en}:")
            elif t.startswith("repeat while "): used["repeat"] += 1; st, en = L(), L(); o.append(f"{st}:"); s.cond(t[13:]); s.jump(en, 1); s.block(kid); s.jump(st, 0); o.append(f"{en}:")
            else:
                m = re.match(r"for each (\w+) from (.+) to (.+)$", t)
                if not m: raise SystemExit("not handled: " + t)
                used["for each"] += 1; h = f"#{i}.{ind}.{lab[0]}"; s.slot(h); s.slot(h + "e"); s.slot(m[1]); s.val(m[2]); s.store(h); s.val(m[3]); s.store(h + "e"); st, en = L(), L(); o.append(f"{st}:")
                s.name(h); s.name(h + "e"); e(f"ldp x2, x3, [x27, #-16]!\n {POP}\n cmp x0, #1\n ccmp x2, #1, #0, eq\n b.ne trap\n cmp x1, x3\n cset x26, le"); s.jump(en, 1)
                s.name(h); s.store(m[1]); s.block(kid); s.name(h); s.num("1"); e(f"ldp x2, x3, [x27, #-16]!\n {POP}\n add x1, x1, x3\n {PUSH}"); s.store(h); s.jump(st, 0); o.append(f"{en}:")
            i = j
done, todo = [], list(ROOTS)
def need(p):
    if p not in done and p not in todo: todo.append(p)
while todo:
    p = todo.pop(0); done.append(p); c = C(p); ps, body = ph[p]
    for x in ps: c.slot(x)
    for _, t in body:
        for n in re.findall(r" as (\w+)$", t): c.slot(n)
    o.append("    .p2align 3"); o.append(f"{c.id}:"); e("stp x28, x30, [sp, #-32]!\n str x25, [sp, #16]\n add x28, x28, x11")
    lit("x12", c.id + "_frame"); a, b = L(), L(); e("mov x13, x28\n add x12, x28, x12"); o.append(f"{a}:"); e(f"cmp x13, x12\n b.hs {b}\n stp xzr, xzr, [x13], #16\n b {a}"); o.append(f"{b}:")
    for x in reversed(ps): c.store(x)
    c.block(body); c.val("unset"); c.leave(); o.append(f"    .set {c.id}_frame, {len(c.slots) * 16}")
asm = ["    .text", "    .p2align 4"]
for r in ROOTS:                                      # test harness entry (not part of a program): C calls run_X(stack, frames, mem, memend), values already on the stack
    i = "P" + re.sub(r"\W", "_", r)
    asm += [f"    .globl _run_{i}", f"_run_{i}:"] + ["    " + x for x in "stp x29, x30, [sp, #-96]!;stp x27, x28, [sp, #16];stp x25, x26, [sp, #32];stp x23, x24, [sp, #48];mov x29, sp;mov x27, x0;mov x28, x1;mov x25, x2;mov x24, x3;mov x11, #0".split(";")] + [f"    bl {i}", "    mov x0, x25"] + ["    " + x for x in "ldp x27, x28, [sp, #16];ldp x25, x26, [sp, #32];ldp x23, x24, [sp, #48];ldp x29, x30, [sp], #96;ret".split(";")]
asm += ["trap: brk #70"]
for t, n in texts.items():
    o += ["    .p2align 4", f"{n}: .quad {len(t)}", f"    .ascii \"{t}\""]
out, n = [], 0
for x in o:                                          # conditional branches to the trap reach 1 MB: fine here
    out.append(x)
open(OUT, "w").write("\n".join(asm + out) + "\n")
print(len(done), "phrases,", sum(len(ph[p][1]) for p in done), "lines; groups used:", dict(used.most_common()))
