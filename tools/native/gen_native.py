#!/usr/bin/env python3
"""Writes assets/native.txt: the data the Neno `neno` needs to link a 0.2 program without C or Python (training tool, never ships).
  - the instruction groups of tools/native/groups.py (linux-arm64), groups_mac.py (macos-arm64) and groups_x86.py (linux-x86, the converter target): bytes, data word fields, loop label
  - the Neno runtime as units, compiled BY THE MODEL with `neno runtime build` (line by line like user source; it stops on any line the model does not read exactly):
    the run loop (with the plugins it uses), values.neno, plugins/bytes.neno
The reference compiler no longer makes the runtime (archived, private). `--check-refc` also builds the sections with it (archived, private)
and fails on any difference: a reference check, never a fallback.
Run again whenever tools/native/*.py, tools/native/runloop.neno, values.neno or a plugins file the run loop uses changes. The groups come from the assets/native.txt that the neno program reads while the runtime is compiled, so after a change of the groups run once, rebuild neno (tools/release/build.neno), run again.
Usage: python3 tools/native/gen_native.py --model W.nmw [--neno NENO] [--jobs N] [--check-refc] [--out FILE]"""
import argparse, os, shutil, subprocess, sys, tempfile
from pathlib import Path
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
N = ROOT / "tools" / "native"
sys.path[:0] = [str(N)] + [str(ROOT / "tools" / d) for d in ("assemble", "format", "grammar", "validate")]
import abi, groups, groups_mac, groups_x86, link

STAGE = ("server", "store", "json", "reply", "request", "rows", "system", "bytes", "text", "login", "crypto")      # the plugins the run loop uses (check_native.STAGE)

ap = argparse.ArgumentParser()
ap.add_argument("--model", default=os.environ.get("NENO_MODEL"), help="the 0.2 model that compiles the runtime (else NENO_MODEL)")
ap.add_argument("--neno", default=os.environ.get("NENO_BIN", "neno"), help="a Neno-built neno (NENO_BIN, else the neno on the PATH)")
ap.add_argument("--jobs", default=None)
ap.add_argument("--check-refc", action="store_true", help="also compile the runtime with the archived reference compiler and fail on any difference")
ap.add_argument("--out", default=str(ROOT / "assets" / "native.txt"))
args = ap.parse_args()
if not args.model: sys.exit("gen_native: give the model with --model (or NENO_MODEL)")

out = []


def group_section(name, g):
    out.append(f"T {name}")
    for n, (b, offs, loop) in g.BUILT.items():
        out.append(f"G {n} {b.hex()} {-1 if loop is None else loop}")
        for p, kind, si, enc in offs:
            out.append(f"O {p} {kind} {-1 if si is None else si} {enc}")
    out.append("W " + " ".join(sorted(link.WRITES)))


assert [o.name for o in abi.OPS][:2] == ["d_port", "d_route"]
group_section("linux-arm64", groups)
group_section("macos-arm64", groups_mac)
group_section("linux-x86", groups_x86)      # the converter: the model writes the arm64 groups, the shell links the same operations with these
missing = [o.name for o in abi.OPS if o.name not in groups_x86.BUILT]
assert not missing, f"operations with no x86-64 group: {missing}"

d = Path(tempfile.mkdtemp(prefix="gen-native-"))      # a fresh folder (a lock file from older plugin versions must not be read)
try:
    (d / "plugins").mkdir()
    for n in STAGE: shutil.copy(ROOT / "plugins" / f"{n}.neno", d / "plugins" / f"{n}.neno")
    for t in ("abi.txt", "groups.txt"): shutil.copy(ROOT / "plugins" / t, d / "plugins" / t)      # the build tool reads the operation and group tables from the plugins folder: without them every line is "no known chunk"
    shutil.copy(N / "runloop.neno", d / "runloop.neno")
    sections = d / "sections.txt"
    cmd = [args.neno, "runtime", "build", "--model", args.model, "--loop", str(d / "runloop.neno"), "--plugins", str(d / "plugins"),
           "--values", str(N / "values.neno"), "--bytes", str(ROOT / "plugins" / "bytes.neno"), "--out", str(sections)]
    if args.jobs: cmd += ["--jobs", str(args.jobs)]
    r = subprocess.run(cmd)
    if r.returncode != 0: sys.exit(f"gen_native: neno runtime build stopped (exit {r.returncode}); native.txt was not written")
    runtime = sections.read_text()
finally:
    shutil.rmtree(d, ignore_errors=True)

if args.check_refc:
    sys.path.insert(0, str(ROOT / "internal" / "archive" / "runtime-by-refc"))
    import check_native, runtime_sections_refc
    assert tuple(check_native.STAGE) == STAGE, "the plugin list of check_native changed: update STAGE here"
    ref = runtime_sections_refc.sections_text()
    if ref != runtime:
        a, b = ref.split("\n"), runtime.split("\n")
        at = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
        sys.exit(f"gen_native: --check-refc FAILED: the model's runtime differs from refc at line {at + 1} of the sections (refc {a[at][:80] if at < len(a) else '-'!r}, model {b[at][:80] if at < len(b) else '-'!r}); native.txt was not written")
    print("check-refc: the model's runtime sections are byte-identical to refc's")

dest = Path(args.out)
dest.write_text("\n".join(out) + "\n" + runtime)
print(f"{dest}: {dest.stat().st_size:,} bytes, {len(abi.OPS)} ops")
