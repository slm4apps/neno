#!/usr/bin/env python3
"""Writes shell/assets/native02.txt: the data the Rust shell needs to link a 0.2 program without C or Python (training tool, never ships).
  - the instruction groups of tools/native/groups.py (linux-arm64), groups_mac.py (macos-arm64) and groups_x86.py (linux-x86, the converter target): bytes, data word fields, loop label
  - the Neno runtime as units, compiled BY THE MODEL with `neno runtime build` (line by line like user source; it stops on any line the model does not read exactly):
    the run loop (with the plugins it uses), values.neno, plugins02/bytes.neno
The reference compiler no longer makes the runtime (archive/runtime-by-refc/). `--check-refc` also builds the sections with it (archive/runtime-by-refc/runtime_sections_refc.py)
and fails on any difference: a reference check, never a fallback.
Run again whenever tools/native/*.py, tools/native/runloop.neno, values.neno or a plugins02 file the run loop uses changes. The groups come from the shell's own
embedded native02.txt while the runtime is compiled, so after a change of the groups run once, rebuild the shell (cargo build --release), run again.
Usage: python3 shell/tools/gen_native02.py --model W.nmw [--neno shell/target/release/neno] [--jobs N] [--check-refc] [--out FILE]"""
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
ap.add_argument("--neno", default=str(ROOT / "shell" / "target" / "release" / "neno"))
ap.add_argument("--jobs", default=None)
ap.add_argument("--check-refc", action="store_true", help="also compile the runtime with the archived reference compiler and fail on any difference")
ap.add_argument("--out", default=str(ROOT / "shell" / "assets" / "native02.txt"))
args = ap.parse_args()
if not args.model: sys.exit("gen_native02: give the model with --model (or NENO_MODEL)")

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

d = Path(tempfile.mkdtemp(prefix="gen-native02-"))      # a fresh folder (a lock file from older plugin versions must not be read)
try:
    (d / "plugins").mkdir()
    for n in STAGE: shutil.copy(ROOT / "plugins02" / f"{n}.neno", d / "plugins" / f"{n}.neno")
    shutil.copy(N / "runloop.neno", d / "runloop.neno")
    sections = d / "sections.txt"
    cmd = [args.neno, "runtime", "build", "--model", args.model, "--loop", str(d / "runloop.neno"), "--plugins", str(d / "plugins"),
           "--values", str(N / "values.neno"), "--bytes", str(ROOT / "plugins02" / "bytes.neno"), "--out", str(sections)]
    if args.jobs: cmd += ["--jobs", str(args.jobs)]
    r = subprocess.run(cmd)
    if r.returncode != 0: sys.exit(f"gen_native02: neno runtime build stopped (exit {r.returncode}); native02.txt was not written")
    runtime = sections.read_text()
finally:
    shutil.rmtree(d, ignore_errors=True)

if args.check_refc:
    sys.path.insert(0, str(ROOT / "archive" / "runtime-by-refc"))
    import check_native, runtime_sections_refc
    assert tuple(check_native.STAGE) == STAGE, "the plugin list of check_native changed: update STAGE here"
    ref = runtime_sections_refc.sections_text()
    if ref != runtime:
        a, b = ref.split("\n"), runtime.split("\n")
        at = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
        sys.exit(f"gen_native02: --check-refc FAILED: the model's runtime differs from refc at line {at + 1} of the sections (refc {a[at][:80] if at < len(a) else '-'!r}, model {b[at][:80] if at < len(b) else '-'!r}); native02.txt was not written")
    print("check-refc: the model's runtime sections are byte-identical to refc's")

dest = Path(args.out)
dest.write_text("\n".join(out) + "\n" + runtime)
print(f"{dest}: {dest.stat().st_size:,} bytes, {len(abi.OPS)} ops")
