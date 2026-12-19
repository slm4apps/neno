#!/usr/bin/env python3
"""`neno test` for the 0.2 path without the C runtime: the same rules and the same output as the earlier Rust shell's testcmd.rs. Interim, until the neno
command itself builds the 0.2 way. Each test is linked with tools/native/link.py and run in the emulator (linux-arm64).
Usage: python3 tools/native/test.py [FILE or FOLDER] [--time SECS]     exit 0 only if every test passes, 1 on a failure, 2 on a usage error.
Plugins are taken from plugins/ beside the test, else from the test's own folder, else from plugins/."""
import re, shutil, sys, tempfile
from pathlib import Path
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path[:0] = [str(HERE)] + [str(ROOT / "tools" / d) for d in ("assemble", "refc", "format", "validate")]
import link, refc, serve_test    # noqa: E402
DONE = "test.done"


def find(path):
    if path.is_file():
        return [path]
    return sorted(p for p in path.rglob("*.test.neno") if not any(x.startswith(".") or x == "target" for x in p.relative_to(path).parts[:-1]))


def stage(source, beside, folder, seen):
    for name in re.findall(r"^use the ([a-z][a-z0-9_]*) plugin\s*$", source, re.M):
        if name in seen:
            continue
        seen.add(name)
        src = next((p for p in (beside / "plugins" / f"{name}.neno", beside / f"{name}.neno", ROOT / "plugins" / f"{name}.neno") if p.is_file()), None)
        if src is None:
            raise RuntimeError(f"the {name} plugin was not found")
        shutil.copy(src, folder / f"{name}.neno")
        stage(src.read_text(), beside, folder, seen)


def run(path, secs):
    """The log of the test and why it ended: None for a clean end, else the failure text."""
    d = Path(tempfile.mkdtemp(prefix="neno-test-"))
    try:
        (d / "plugins").mkdir()
        text = path.read_text()
        seen = set()
        stage(text, path.resolve().parent, d / "plugins", seen)
        (d / "test.neno").write_text(text)
        blocks = refc.compile_source(text, path=d / "test.neno")
        if any(o in ("d_table", "row_begin", "row_add", "find_all", "find_row") for b in blocks for o in b.unit.ops):
            # tables are kept by the run loop, as in a server program (serve_test.build)
            loop = (HERE / "runloop.neno").read_text()
            stage(loop, path.resolve().parent, d / "plugins", seen)
            (d / "runloop.neno").write_text(loop)
            names = lambda bs: {b.unit.strings[0] for b in bs if b.unit.ops[0] == "d_define"}
            own = names(blocks) | {"run loop", b"run loop"}      # the store starts, the web server does not: its loop is an empty phrase, and the route only makes the linker write the dispatcher
            blocks = [b for b in refc.compile_source(loop, path=d / "runloop.neno") if not (b.unit.ops[0] == "d_define" and b.unit.strings[0] in own)] + blocks
            blocks += refc.compile_source('define "run loop"\n  give back 1\n\nserve on port 8080\n\nwhen someone GETs /neno-test\n  reply with "x"\n')
        blocks += refc.compile_source((HERE / "values.neno").read_text())
        have = {b.unit.strings[0] for b in blocks if b.unit.ops[0] == "d_define"}
        blocks += [b for b in refc.compile_source((ROOT / "plugins" / "bytes.neno").read_text()) if b.unit.strings[0] not in have]
        kind = lambda b: {"d_define": 0, "d_start": 2}.get(b.unit.ops[0], 1)
        L, blob = link.link(sorted(blocks, key=kind), test=False)
        if L.missing:
            raise RuntimeError(f"names that nothing defines: {sorted(L.missing)}")
        e = serve_test.native_class()(blob, L.phr.get("\0main", L.phr.get("\0start")), [], scratch=str(d), max_insns=40_000_000_000, wall_s=secs)
        e.clock_ns = 1781654400 * 10**9
        res = e.run()
        why = None
        if res.fault:
            why = f"the program crashed: {res.fault}"
        elif res.reason not in ("exit", "returned") or res.exit_code:
            why = f"the program did not end by itself: {res.reason}" if res.reason not in ("exit", "returned") else f"the program ended with exit code {res.exit_code}"
        return bytes(res.stdout).decode(errors="replace"), why
    finally:
        shutil.rmtree(d, ignore_errors=True)


def judge(log, why, with_test, want):
    lines, passed, failed = log.splitlines(), 0, []
    if with_test:
        for i, l in enumerate(lines):
            if l.startswith("ok "):
                passed += 1
            elif l.startswith("bad "):
                more = []
                for x in lines[i + 1:i + 3]:
                    if not x.startswith("  "):
                        break
                    more.append(x)
                failed.append("\n".join([l[4:]] + more))
        if not passed and not failed:
            failed.append("it made no checks")
        if why is None and lines[-1:] != [DONE]:
            failed.append(f"it stopped before its end: the last line is not {DONE}")
    elif want is None:
        failed.append("it has no checks: use the test plugin, or put the wanted output in a .expect file beside it")
    else:
        w = want.splitlines()
        for i in range(max(len(w), len(lines))):
            a, b = (x[i] if i < len(x) else "<no line>" for x in (lines, w))
            if i < len(w) and i < len(lines) and a == b:
                passed += 1
            else:
                failed.append(f"line {i + 1}\n  got {a}\n  want {b}")
        if not w:
            failed.append("the .expect file is empty")
    return passed, failed + ([why] if why else [])


def main(a):
    secs = 800
    if "--time" in a:
        i = a.index("--time")
        if i + 1 >= len(a) or not a[i + 1].isdigit():
            print("--time needs a number of seconds", file=sys.stderr); return 2
        secs = int(a[i + 1]); del a[i:i + 2]
    path = Path(a[0] if a else ".")
    if len(a) > 1 or any(x.startswith("-") for x in a) or not path.exists():
        print(__doc__, file=sys.stderr); return 2
    files = find(path)
    if not files:
        print(f"no test files (*.test.neno) in {path}"); return 1
    tp = tf = 0
    for f in files:
        exp = f.with_name(f.name[:-len(".test.neno")] + ".expect")
        try:
            log, why = run(f, secs)
            p, bad = judge(log, why, re.search(r"^use the test plugin\s*$", f.read_text(), re.M), exp.read_text() if exp.is_file() else None)
        except (Exception, SystemExit) as e:
            p, bad = 0, [f"it was not built: {str(e)[:300]}"]
        print(f"{'FAIL' if bad else 'ok  '} {f}: {p} passed, {len(bad)} failed", flush=True)
        for b in bad[:10]:
            print("       " + b.replace("\n", "\n       "))
        tp += p; tf += len(bad)
    print(f"{len(files)} files, {tp} passed, {tf} failed")
    return 1 if tf else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
