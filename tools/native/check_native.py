#!/usr/bin/env python3
"""Native data check (0.2): refc units -> the linker (tools/native/link.py, the reference of the Neno linker) with the group bytes of the seed (assembled by the Neno assembler,
tools/native/asmneno.py) -> a linux-x86 or linux-arm64 program file (elfwrite.py), run natively. No clang, no C runtime, no sqlite.
Switch: NENO_CHECK=native (default: the clang path of tools/assemble/assemble.py). Target: NENO_CHECK_TARGET (default linux-x86; the program runs only on a Linux x86-64 host).

  assemble(units, outdir)            -> path of the program file (same call as assemble.assemble, so harness.py and chain_sample.py need no other change)
  run_start(units, work, secs=60)    -> (return code, stdout, stderr, names of the tables that have rows in the store file) for a program that only has `when the program starts`
  python3 check_native.py FILE.neno  build and run one source, print its output
The check keeps the same keep/drop rule as the clang path: the caller compares what the program printed or replied with the oracle."""
import os, platform, re, sys, tempfile
from pathlib import Path
from types import SimpleNamespace as NS

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path[:0] = [str(HERE)] + [str(ROOT / "tools" / d) for d in ("assemble", "refc", "format", "grammar", "validate")]
import link, refc, elfwrite                    # noqa: E402

TARGET = os.environ.get("NENO_CHECK_TARGET", "linux-x86")
STAGE = ("server", "store", "json", "reply", "request", "rows", "system", "bytes", "text", "login", "crypto")
EXIT_UNIT = 'when the program starts\n  ask the system for call 94 with 0 as ended\n'      # elfwrite.ends: a program with no handler must end itself
_loop_names = None


def native_ok():
    """can this host run the program file itself (Linux x86-64 for linux-x86, Linux arm64 for linux-arm64)?"""
    m = platform.machine().lower()
    return sys.platform.startswith("linux") and ((TARGET == "linux-x86" and m in ("x86_64", "amd64")) or (TARGET == "linux-arm64" and m in ("aarch64", "arm64")))


def _put(t, src):
    """write a copy only when it differs, and atomically: workers of a pool share this folder, and one that reads a half written file links a program without its phrases (a hung pool, 18 Dec)"""
    if t.exists() and t.read_bytes() == src:
        return
    tmp = t.with_name(f".{t.name}.{os.getpid()}")
    tmp.write_bytes(src)
    os.replace(tmp, t)


def _plugins_dir():
    d = Path(tempfile.gettempdir()) / f"neno-native-check-{os.getuid()}"
    (d / "plugins").mkdir(parents=True, exist_ok=True)
    for n in STAGE:
        _put(d / "plugins" / f"{n}.neno", (ROOT / "plugins" / f"{n}.neno").read_bytes())
    _put(d / "runloop.neno", (HERE / "runloop.neno").read_bytes())
    return d


def needs_loop(units):
    """the run loop (tables, routes, the store) is linked when a unit uses an op it defines as a phrase, or has a handler or a port"""
    global _loop_names
    if _loop_names is None:
        _loop_names = set(re.findall(r'^define "([a-z_0-9]+)"', (HERE / "runloop.neno").read_text(), re.M))
    def walk(u):      # the operations of a unit and of its children: a phrase body (define ... wait 1 seconds) holds its operations in a child unit
        yield from u.ops
        for c in u.children:
            yield from walk(c)
    return any(o in _loop_names or o in link.HANDLER_OPS or o == "d_port" for u in units for o in walk(u))


def with_exit(units):
    """elfwrite.ends at the unit level: the exit call goes at the end of the last start block (a separate start block after it is not run), or into a new start block"""
    import abi
    ex = refc.compile_source(EXIT_UNIT)[0].unit.children[0]
    at = [i for i, u in enumerate(units) if u.ops[0] == "d_start"]
    if not at:
        return units + [b.unit for b in refc.compile_source(EXIT_UNIT)]
    i = at[-1]; st = units[i]; body = st.children[0]
    new_body = abi.Unit(list(body.ops) + list(ex.ops), list(body.strings) + list(ex.strings), list(body.children) + list(ex.children))
    return units[:i] + [abi.Unit(list(st.ops), list(st.strings), [new_body])] + units[i + 1:]


def build(units):
    """-> (linker, blob, program file bytes)"""
    link.set_target(TARGET)
    d = _plugins_dir()
    has_handler = any(o in link.HANDLER_OPS or o == "d_port" for u in units for o in u.ops)
    units = list(units)
    if not has_handler:
        units = with_exit(units)
    blocks = [NS(unit=u) for u in units]
    if needs_loop(units):
        if not has_handler:      # tables are kept by the run loop, whose dispatcher the linker writes only for a program with a route (tools/native/test.py does the same)
            blocks += refc.compile_source('serve on port 8080\n\nwhen someone GETs /neno-check\n  reply with "x"\n')
        loop = refc.compile_source((d / "runloop.neno").read_text(), path=d / "runloop.neno")
        blocks = loop + blocks
    blocks += refc.compile_source((HERE / "values.neno").read_text())
    have = {b.unit.strings[0] for b in blocks if b.unit.ops[0] == "d_define"}
    blocks += [b for b in refc.compile_source((ROOT / "plugins" / "bytes.neno").read_text()) if b.unit.strings[0] not in have]
    starts = [b for b in blocks if b.unit.ops[0] == "d_start"]
    order = [b for b in blocks if b.unit.ops[0] == "d_define"] + [b for b in blocks if b.unit.ops[0] not in ("d_define", "d_start")] + starts
    try:
        L, blob = link.link(order, test=False)
    except SystemExit as e:
        raise RuntimeError(f"link: {e}")
    if getattr(L, "missing", None):
        raise RuntimeError(f"names that nothing defines: {sorted(L.missing)}")
    return L, blob, elfwrite.make(TARGET, L, blob)


def assemble(units, outdir, runtime=None, macho=None, files=None):
    """the native counterpart of assemble.assemble: the program file is outdir/app"""
    out = Path(outdir)
    out.mkdir(parents=True, exist_ok=True)
    _, _, elf = build(units)
    app = out / "app"
    if not files:
        app.write_bytes(elf)
        app.chmod(0o755)
        return app
    # built in files (the C runtime embeds them in files.c): the native server reads the folder named by `serve the files in "FOLDER"` (relative to the working folder), so the files are written
    # to outdir/FOLDER and `app` is a launcher that starts the program in outdir
    folder = next((u.strings[0].decode() for u in units for i, o in enumerate(u.ops) if o == "d_files"), "files")
    if folder.startswith("/") or ".." in folder.split("/"):
        raise ValueError(f"files folder {folder!r} is not a plain relative folder")
    for url, data in files:
        f = out / folder / url.lstrip("/")
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(data)
    (out / "app.elf").write_bytes(elf)
    (out / "app.elf").chmod(0o755)
    app.write_text('#!/bin/sh\nd=$(cd "$(dirname "$0")" && pwd)\ncd "$d" && exec "$d/app.elf" "$@"\n')
    app.chmod(0o755)
    return app


def tables_with_rows(logfile):
    names = []
    if Path(logfile).exists():
        for m in re.finditer(rb"^[AUD] (\S+) ", Path(logfile).read_bytes(), re.M):
            n = m.group(1).decode()
            if n not in names:
                names.append(n)
    return names


def run_start(units, work, secs=60, env=None):
    import subprocess
    if not native_ok():
        raise RuntimeError(f"this host cannot run a {TARGET} program file ({sys.platform} {platform.machine()})")
    work = Path(work)
    work.mkdir(parents=True, exist_ok=True)
    app = assemble(units, work)
    log = work / "neno.log"
    e = dict(os.environ if env is None else env, NENO_DB="neno.log", NENO_MAX_LOOP="100000")      # the store takes a RELATIVE name (an absolute one is a bad path: store.open gives 0 and every table stays empty)
    r = subprocess.run([str(app)], capture_output=True, timeout=secs, env=e, cwd=work)
    return r.returncode, r.stdout.decode(errors="replace"), r.stderr.decode(errors="replace"), tables_with_rows(log)


if __name__ == "__main__":
    src = Path(sys.argv[1]).read_text()
    with tempfile.TemporaryDirectory(prefix="neno-native-") as d:
        rc, out, err, names = run_start([b.unit for b in refc.compile_source(src, path=Path(sys.argv[1]))], d)
        print(out, end="")
        print(f"[exit {rc}; tables with rows: {names}]", file=sys.stderr)
