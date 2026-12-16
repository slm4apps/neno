#!/bin/bash
# Host build of a program with the real runtime (Mac arm64, Mach-O): runtime/build-host.sh NAME OUTDIR
# Same aarch64 unit bytes as the Linux ELF build; only the container format differs.
# The Linux static ELF build (cc -static, units.s from programs.py without --macho) needs a Linux
# aarch64 or qemu host and is not run on this Mac.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
name="$1"; out="$2"
[ -f "$here/tools/assemble/programs.py" ] || { echo "build-host.sh: the test program builder (tools/assemble) is not part of this release, so this check cannot run here" >&2; exit 2; }
python3 -I "$here/tools/assemble/programs.py" build "$name" "$out" --macho >/dev/null
clang -arch arm64 -O2 -Wall -I"$out" "$here/runtime/runtime.c" "$out/units.s" -lsqlite3 -o "$out/app"
echo "$out/app"
