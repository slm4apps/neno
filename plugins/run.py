#!/usr/bin/env python3
"""Runs the plugins tests on the reference path (the checker only; refc + the runtime built the way tools/tests/stress/run.py builds programs, without the Rust validator).
For each plugins/NAME.test.neno: the plugin plugins/NAME.neno (and the plugins it uses) is staged as plugins/NAME.neno beside the test, the test is built and run, and its stdout is compared with
plugins/NAME.expect. The expected output is NOT typed by hand: it is what the same program prints when every `do "..."` call is replaced by the built in word it re-implements
(the C runtime's join, the part of, the position of, the first byte that is one of): see CHECKS below. `--write` stores that output as NAME.expect.
Usage: python3 -I plugins/run.py [name ...] [--write]     NENO_ROOT=path overrides the Neno repo folder (default: the folder above plugins). Exit 0 only if all pass."""
import os, re, shutil, subprocess, sys, tempfile
from pathlib import Path
HERE = Path(__file__).resolve().parent
ROOT = Path(os.environ.get("NENO_ROOT", HERE.parent)).resolve()
sys.path[:0] = [str(ROOT / "tools" / d) for d in ("assemble", "refc", "validate")]
import assemble, refc, validate    # noqa: E402
TMP = Path(tempfile.mkdtemp(prefix="plugins-"))
ARG = r'("[^"]*"|the \w+|\d+)'
# bytes phrase -> the built in word it must agree with (regex over the `do` line, replacement)
CHECKS = {"store": [    # the log store against the table sentences of the C runtime (SQLite, NENO_DB=:memory:). store.open: the table stays in the one database, which is what replaying the log gives
    (r'^do "store\.open" with .* as (\w+)$', r"remember 1 as \1"),
    (rf'^do "store\.find" with "(\w+)", "(\w+)" and {ARG} as (\w+)$', "find the sk_f in \\1 whose \\2 is \\3\nremember the sk_f as \\4"),
    (r'^do "store\.find all" with "(\w+)" as (\w+)$', "find all the sk_l in \\1\nremember the sk_l as \\2"),
    (r'^do "store\.close" as (\w+)$', r"remember 0 as \1"),
    (rf'^do "store\.row" with "(\w+)" and (\d+) as (\w+)$', "find the sk_f in \\1 whose id is \\2\nremember the sk_f as \\3"),
    (rf'^do "store\.find all is" with "(\w+)", "(\w+)" and {ARG} as (\w+)$', "find all the sk_l in \\1 whose \\2 is \\3\nremember the sk_l as \\4"),
    (rf'^do "store\.find where" with "(\w+)", "is", "(\w+)" and {ARG} as (\w+)$', "find all the sk_l in \\1 whose \\2 is \\3\nremember the sk_l as \\4"),
    (rf'^do "store\.find where" with "(\w+)", "less", "(\w+)" and {ARG} as (\w+)$', "find all the sk_l in \\1 whose \\2 is less than \\3\nremember the sk_l as \\4"),
    (rf'^do "store\.find where" with "(\w+)", "more", "(\w+)" and {ARG} as (\w+)$', "find all the sk_l in \\1 whose \\2 is more than \\3\nremember the sk_l as \\4"),
    (rf'^do "store\.find where" with "(\w+)", "has", "(\w+)" and {ARG} as (\w+)$', "find all the sk_l in \\1 whose \\2 contains \\3\nremember the sk_l as \\4"),
    (rf'^do "store\.set" with "(\w+)", (\d+), "(\w+)" and {ARG} as (\w+)$', "find the sk_u in \\1 whose id is \\2\nset \\3 of the sk_u to \\4\nremember the sk_u as \\5"),
    (rf'^do "store\.remove" with "(\w+)" and (\d+) as (\w+)$', "find the sk_r in \\1 whose id is \\2\nremove the sk_r\nremember 0 as \\3"),
    (r'^do "store\.remove all" with "(\w+)" as (\w+)$', "remove everything from \\1\nremember 0 as \\2"),
    (r'^do "store\.error" as (\w+)$', r'log "refused: already exists"\nremember "already exists" as \1'),
    (r'^do "store\.compact" as (\w+)$', r"remember 0 as \1"),
    (r'^do "sys\.read file" with "[^"]*" as (\w+)$', r'remember "x" as \1'),
    (rf'^do "check" with ("[^"]*") and (.+) as (\w+)$', 'join "ok " and \\1 as okline\nlog the okline\nremember 1 as \\3'),
    (r'^do "sys\.write file" with .* as (\w+)$', r"remember 0 as \1"),
    (r'^do "store\.count" with "(\w+)" as (\w+)$', "find all the sk_l in \\1\nremember the number of sk_l as \\2"),
],
"rows": [    # rows.where *: the list is the rows of a table (`find all the NAME_rows in NAME`); the built in is `find all ... whose F is / is less than / is more than / contains V` on that table.
    # rows.sort / rows.sort desc / rows.page: the built in sorts or pages a copy of the list (join makes the held copy)
    (rf'^do "rows\.where is" with the (\w+)_rows, "(\w+)" and {ARG} as (\w+)$', "find all the rk_hit in \\1 whose \\2 is \\3\nremember the rk_hit as \\4"),
    (rf'^do "rows\.where less" with the (\w+)_rows, "(\w+)" and {ARG} as (\w+)$', "find all the rk_hit in \\1 whose \\2 is less than \\3\nremember the rk_hit as \\4"),
    (rf'^do "rows\.where more" with the (\w+)_rows, "(\w+)" and {ARG} as (\w+)$', "find all the rk_hit in \\1 whose \\2 is more than \\3\nremember the rk_hit as \\4"),
    (rf'^do "rows\.where has" with the (\w+)_rows, "(\w+)" and {ARG} as (\w+)$', "find all the rk_hit in \\1 whose \\2 contains \\3\nremember the rk_hit as \\4"),
    (r'^do "rows\.sort" with the (\w+) and "(\w+)" as (\w+)$', "join \"\" and the \\1 as rk_s\nsort the rk_s by \\2\nremember the rk_s as \\3"),
    (r'^do "rows\.sort desc" with the (\w+) and "(\w+)" as (\w+)$', "join \"\" and the \\1 as rk_s\nsort the rk_s by \\2 descending\nremember the rk_s as \\3"),
    (rf'^do "rows\.page" with the (\w+), {ARG} and (\d+) as (\w+)$', "join \"\" and the \\1 as rk_p\nshow page \\2 of rk_p with \\3 per page\nremember the rk_p as \\4"),
], "reply": [    # no built in word makes reply bytes outside a route: the plugin test compares each result with bytes captured from the real C runtime and prints "ok NAME" or "bad NAME";
    # the stand in program (no plugin) gives each plugin call a placeholder and prints "ok NAME" for every case, so the plugin must print exactly the same ok lines and nothing else
    (r'^do "reply\.[a-z ]+" with (.+) as (\w+)$', r'remember "x" as \2'),
    (rf'^do "same" with {ARG}, {ARG} and {ARG} as (\w+)$', 'join "ok " and \\1 as okline\nlog the okline\nremember 1 as \\4'),
], "request": [    # no built in word reads a request from bytes: the plugin test compares what the plugin reads from each request with the reply captured from the real C runtime (a route that echoes what it sees)
    # and prints "ok NAME" or "bad NAME"; the stand in program (no plugin) gives each plugin call a placeholder and prints "ok NAME" for every case, so the plugin must print exactly the same ok lines and nothing else
    (r'^do "http\.[a-z ]+" with (.+) as (\w+)$', r'remember "x" as \2'),
    (rf'^do "same" with {ARG}, {ARG} and {ARG} as (\w+)$', 'join "ok " and \\1 as okline\nlog the okline\nremember 1 as \\4'),
], "json": [
    # json.field = the built in `the field named`; json.count and json.item = what a `for each` loop over the list gives (the built in `the number of` counts only objects)
    (rf'^do "json.field" with {ARG} and {ARG} as (\w+)$', r"remember the field named \2 of \1 as \3"),
    (rf'^do "json.count" with {ARG} as (\w+)$', "remember 0 as \\2\nfor each jk_item in \\1\n  calculate the \\2 plus 1 as \\2"),
    (rf'^do "json.item" with {ARG} and {ARG} as (\w+)$', "remember the unset as \\3\ncalculate \\2 plus 0 as jk_want\nremember 0 as jk_at\nfor each jk_item in \\1\n  if the jk_at is the jk_want\n    remember the jk_item as \\3\n  calculate the jk_at plus 1 as jk_at"),
], "bytes": [
    (rf'^do "join of" with {ARG} and {ARG} as (\w+)$', r"join \1 and \2 as \3"),
    (rf'^do "part of" with {ARG}, {ARG} and {ARG} as (\w+)$', r"remember the part of \1 from \2 to \3 as \4"),
    (rf'^do "position of" with {ARG}, {ARG} and {ARG} as (\w+)$', r"remember the position of \1 in \2 from \3 as \4"),
    (rf'^do "first of" with {ARG}, {ARG} and {ARG} as (\w+)$', r"remember the position in \1 from \2 of the first byte that is one of \3 as \4"),
    (rf'^do "first not of" with {ARG}, {ARG} and {ARG} as (\w+)$', r"remember the position in \1 from \2 of the first byte that is not one of \3 as \4"),
], "sys": [
    # a path the C words refuse ends the program, so it cannot be run in the same program: see REFUSED and check_refused. The stand ins keep the plugin's documented answer (unset, -1)
    (rf'^do "sys.read file" with "(?:/[^"]*|[^"]*//[^"]*|(?:[^"]*/)?\.\.(?:/[^"]*)?|)" as (\w+)$', r'read the bytes of the file "refused-stand-in.bin" as \1'),
    (rf'^do "sys.write file" with ("(?:/[^"]*|[^"]*//[^"]*|(?:[^"]*/)?\.\.(?:/[^"]*)?|)"), {ARG} and {ARG} as (\w+)$', r"calculate 0 minus 1 as \4"),
    (rf'^do "sys.read file" with {ARG} as (\w+)$', r"read the bytes of the file \1 as \2"),
    (rf'^do "sys.write file" with {ARG}, {ARG} and {ARG} as (\w+)$', "write the first \\3 bytes of \\2 to the file \\1\nremember \\3 as \\4"),
], "text": [    # the C condition and text words: `X contains Y`, `X starts with Y`, `lowercase`, `make a slug`, `round`; shape checks for the clock and the random code (see the test)
    (rf'^do "c_contains" with {ARG} and {ARG} as (\w+)$', "remember 0 as \\3\nif \\1 contains \\2\n  remember 1 as \\3"),
    (rf'^do "c_starts" with {ARG} and {ARG} as (\w+)$', "remember 0 as \\3\nif \\1 starts with \\2\n  remember 1 as \\3"),
    (rf'^do "lowercase_as" with {ARG} as (\w+)$', r"lowercase \1 as \2"),
    (rf'^do "slug_as" with {ARG} as (\w+)$', r"make a slug from \1 as \2"),
    (rf'^do "round_as" with {ARG} and (\d+) as (\w+)$', r"round \1 to \2 decimals as \3"),
    (r'^do "sign_token_as" with the nothing, .* as (\w+)$', r"remember the unset as \1"),
    (rf'^do "sign_token_as" with {ARG}, {ARG}, {ARG} and {ARG} as (\w+)$', r'remember "x" as \5'),
    (r'^do "v_now" as (\w+)$', r"remember the current time as \1"),
    (rf'^do "iso of" with {ARG} as (\w+)$', r'remember "x" as \2'),
    (rf'^do "same" with {ARG}, {ARG} and {ARG} as (\w+)$', 'join "ok " and \\1 as okline\nlog the okline\nremember 1 as \\4'),
    (rf'^do "random_as" with (\d+) as (\w+)$', r"make a random code of \1 characters as \2"),
], "test": [    # the checks of test: every case in the test passes, so the stand in program prints `ok NAME` for each check call and `test.done` for the last one. The phrases that decide a check (test.equal, test.show) are tested through the same checks
    (rf'^do "test\.(?:same|not same)" with {ARG}, {ARG} and {ARG} as (\w+)$', 'join "ok " and \\1 as okline\nlog the okline\nremember 1 as \\4'),
    (rf'^do "test\.(?:missing|true)" with {ARG} and {ARG} as (\w+)$', 'join "ok " and \\1 as okline\nlog the okline\nremember 1 as \\3'),
    (r'^do "test\.done" as (\w+)$', 'log "test.done"\nremember 1 as \\1'),
    (rf'^do "test\.equal" with {ARG} and {ARG} as (\w+)$', 'remember 0 as \\3\nif \\1 is \\2\n  remember 1 as \\3'),
    (rf'^do "test\.show" with {ARG} as (\w+)$', 'remember "<missing>" as \\2\nif \\1 is \\1\n  join "" and \\1 as \\2'),
], "crypto": [    # no built in word does SHA-256, HMAC or base64 (the C words only hash passwords and sign tokens): the plugin test compares each result with a known vector and prints "ok NAME" or "bad NAME";
    # the stand in program (no plugin) skips the computing (placeholder values) and prints "ok NAME" for every vector, so the plugin must print exactly the same ok lines and nothing else
    (rf'^do "(?:sha256 of|hex of|base64 of|base64url of)" with {ARG} as (\w+)$', r'remember "x" as \2'),
    (rf'^do "hmac sha256 of" with {ARG} and {ARG} as (\w+)$', r'remember "x" as \3'),
    (rf'^do "same" with {ARG}, {ARG} and {ARG} as (\w+)$', 'join "ok " and \\1 as okline\nlog the okline\nremember 1 as \\4'),
], "fingerprint": [    # the picture of a model file: the test compares the size and the sha256 of the bytes with what the logo tool --terminal wrote for plugins/fingerprint.data.nmw (vectors typed in the test); the stand in program skips the computing
    (rf'^do "fingerprint\.render" with {ARG} and {ARG} as (\w+)$', r'remember 1 as \3'),
    (rf'^do "(?:sha256 of|hex of)" with {ARG} as (\w+)$', r'remember "x" as \2'),
    (rf'^do "fingerprint\.bytes" with {ARG} as (\w+)$', r'remember "x" as \2'),
    (rf'^do "same" with {ARG}, {ARG} and {ARG} as (\w+)$', 'join "ok " and \\1 as okline\nlog the okline\nremember 1 as \\4'),
], "login": [    # passwords and tokens: every plugin result is compared in the test with a value the C words gave (vectors typed in the test); the stand in program skips the computing and prints "ok NAME" for every vector
    (rf'^do "(?:base64url decode|hex of)" with {ARG} as (\w+)$', r'remember "x" as \2'),
    (rf'^do "read_token_as" with {ARG}(?:, | and ){ARG}(?:, | and ){ARG} as (\w+)$', r'remember "x" as \4'),
    (rf'^do "pbkdf2_as" with {ARG}(?:, | and ){ARG}(?:, | and ){ARG} as (\w+)$', r'remember "x" as \4'),
    (rf'^do "c_matches" with {ARG}(?:, | and ){ARG} as (\w+)$', r'remember "x" as \3'),
    (rf'^do "c_matches_rounds" with {ARG}(?:, | and ){ARG}(?:, | and ){ARG} as (\w+)$', r'remember "x" as \4'),
    (rf'^do "same" with {ARG}, {ARG} and {ARG} as (\w+)$', 'join "ok " and \\1 as okline\nlog the okline\nremember 1 as \\4'),
]}
REFUSED = re.compile(r'^do "sys\.(read|write) file" with ("(?:/[^"]*|[^"]*//[^"]*|(?:[^"]*/)?\.\.(?:/[^"]*)?|)")')


def builtin_version(name, text):
    out = []
    cells = None    # store: a line `#= name as "Ada", age as 36` before a store.add / store.update line gives the cells for the built in `add a row to T with CELLS` (a held JSON text cannot be given to `add`)
    for line in text.splitlines():
        if line.strip() == f"use the {name} plugin":
            continue
        ind, body = line[:len(line) - len(line.lstrip())], line.strip()
        if name == "store" and body.startswith("#="):
            cells = body[2:].strip(); out.append(line); continue
        m = re.match(r'^do "store\.add" with "(\w+)" and the \w+ as (\w+)$', body)
        if name == "store" and m:
            out.append(f"{ind}add a row to {m[1]} with {cells}\n{ind}remember the new {m[1]} as {m[2]}"); continue
        m = re.match(r'^do "store\.update" with "(\w+)", (\d+) and the \w+ as (\w+)$', body)
        if name == "store" and m:
            sets = "\n".join(f"{ind}set {c[0]} of the sk_u to {c[1]}" for c in re.findall(r'(\w+) as ("[^"]*"|the \w+|[\w.-]+)', cells))
            out.append(f"{ind}find the sk_u in {m[1]} whose id is {m[2]}\n{sets}\n{ind}remember the sk_u as {m[3]}"); continue
        for pat, rep in CHECKS[name]:
            if re.match(pat, body):
                line = "\n".join(ind + x for x in re.sub(pat, rep, body).split("\n")); break
        out.append(line)
    return "\n".join(out) + "\n"


def stage(name, folder, seen=None):
    """Copies the plugin NAME and, depth first, every plugin it says `use the X plugin` for, into the test's plugins/ folder (the loader reads a plugin's own use lines from there)."""
    seen = set() if seen is None else seen
    if name in seen:
        return
    seen.add(name)
    shutil.copy(HERE / f"{name}.neno", folder / f"{name}.neno")
    for line in (HERE / f"{name}.neno").read_text().splitlines():
        m = re.match(r"^use the ([a-z][a-z0-9_]*) plugin\s*$", line)
        if m:
            stage(m[1], folder, seen)


def build(src, tag):
    blocks = refc.compile_source(src.read_text(), path=src)
    errs = [f for b in blocks for f in validate.validate(b.unit, top=True)]
    if errs:
        raise RuntimeError("python validator: " + str(errs[0]))
    return assemble.assemble([b.unit for b in blocks], TMP / tag)


def run(app, work):
    r = subprocess.run([str(app)], capture_output=True, timeout=60, cwd=work, env=dict(os.environ, NENO_DB=":memory:", NENO_FILES=str(work)))
    return r.returncode, r.stdout.decode(errors="replace"), r.stderr.decode(errors="replace")


def check_refused(n, text, work):
    """Every refused path literal in the test must end a program that uses the C word (so the plugin's refusal equals the C refusal). Returns the number of paths that were not refused."""
    bad, seen = 0, set()
    for line in text.splitlines():
        m = REFUSED.match(line.strip())
        if not m or (m[1], m[2]) in seen:
            continue
        seen.add((m[1], m[2]))
        body = f"read the bytes of the file {m[2]} as d" if m[1] == "read" else f'write "x" to the file {m[2]}'
        (work / "refused.neno").write_text(f'when the program starts\n  {body}\n  log "not reached"\n')
        try:
            rc, out, _ = run(build(work / "refused.neno", f"{n}-refused-{len(seen)}"), work)
        except (Exception, SystemExit) as e:
            rc, out = 0, f"build error {str(e)[:100]}"
        if rc == 0 or "not reached" in out:
            print(f"REFUSED-FAIL {n}: the C word did not refuse {m[1]} {m[2]} (rc={rc})"); bad += 1
    print(f"refused paths checked against the C words: {len(seen)}, not refused: {bad}") if seen else None
    return bad


def main():
    write = "--write" in sys.argv
    names = [a for a in sys.argv[1:] if not a.startswith("--")] or sorted(p.name[:-len(".test.neno")] for p in HERE.glob("*.test.neno"))
    bad = 0
    for n in names:
        text = (HERE / f"{n}.test.neno").read_text()
        work = TMP / n; (work / "plugins").mkdir(parents=True)
        stage(n, work / "plugins")
        for data in HERE.glob(f"{n}.data.*"):
            shutil.copy(data, work / data.name.replace(f"{n}.data.", "model-for-test."))
        (work / "test.neno").write_text(text); (work / "check.neno").write_text(builtin_version(n, text))
        try:
            rc, out, err = run(build(work / "test.neno", n + "-plugin"), work)
            rc2, ref, err2 = run(build(work / "check.neno", n + "-builtin"), work)
        except (Exception, SystemExit) as e:
            print(f"BUILD-FAIL {n}: {str(e)[:500]}"); bad += 1; continue
        if rc2 != 0:
            print(f"CHECK-FAIL {n}: the built in version exited {rc2}: {err2[:300]}"); bad += 1; continue
        bad += check_refused(n, text, work)
        exp = HERE / f"{n}.expect"
        if write:
            exp.write_text(ref)
        want = exp.read_text() if exp.exists() else None
        if rc == 0 and out == ref and out == want:
            print(f"ok {n}: {len(out.splitlines())} lines, the plugin in Neno equals the built in words and {n}.expect")
        else:
            bad += 1
            print(f"FAIL {n}: rc={rc} err={err[:300]!r}")
            for i, (a, b) in enumerate(zip(out.splitlines(), ref.splitlines())):
                if a != b:
                    print(f"  line {i + 1}: plugin {a!r}, built in {b!r}")
                    if not os.environ.get("ALLDIFF"): break
            else:
                print(f"  lengths: plugin {len(out.splitlines())}, built in {len(ref.splitlines())}, expect {None if want is None else len(want.splitlines())}")
    shutil.rmtree(TMP, ignore_errors=True)
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
