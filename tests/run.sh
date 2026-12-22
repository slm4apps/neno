#!/bin/sh
# make test: runs every *.test.neno file of tests/ and plugins/ with the Neno `neno` program (`neno test`). No Rust.
#   NENO              the neno program; default: NENO_RELEASE_DIR/TARGET/bin/neno, the folder that tools/release/build.neno writes
#                     (NENO_RELEASE_DIR default: dist/release; TARGET is this machine: macos-arm64, linux-arm64 or linux-x86)
#   MODEL (or NENO_MODEL)   the model file (.nmw); default: the one `neno` finds itself
#   NENO_TEST_TIME    seconds a test may run (default: the neno default)
# Exit code: 0 when every test passes, otherwise what `neno test` gives; 2 when there is no neno program.
set -eu
here="$(cd "$(dirname "$0")/.." && pwd)"
if [ -z "${NENO:-}" ]; then
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64) tdir=macos-arm64 ;;
    Linux-aarch64|Linux-arm64) tdir=linux-arm64 ;;
    Linux-x86_64|Linux-amd64) tdir=linux-x86 ;;
    *) echo "tests/run.sh: this machine is not a Neno host; set NENO" >&2; exit 2 ;;
  esac
  NENO="${NENO_RELEASE_DIR:-$here/dist/release}/$tdir/bin/neno"
fi
[ -x "$NENO" ] || { echo "tests/run.sh: no neno program at $NENO. Build one with tools/release/build.neno (NENO_RELEASE_DIR names its folder) or set NENO." >&2; exit 2; }
model="${MODEL:-${NENO_MODEL:-}}"
# check.py formats reads the model from NENO_MODEL, so pass the chosen one on
[ -z "$model" ] || export NENO_MODEL="$model"
export NENO_UPDATE_CHECK=off
# the tests read repository files by full path: `neno test` runs them in the sandbox, whose folder is not this one
[ -n "${NENO_NATIVE:-}" ] || export NENO_NATIVE="$PWD/assets/native.txt"
[ -n "${NENO_PLUGINS:-}" ] || export NENO_PLUGINS="$PWD/plugins"
status=0
if [ -f "$here/tools/pipeline/check.py" ] && command -v python3 >/dev/null 2>&1; then
  echo "tests/run.sh: check.py formats"
  python3 -I "$here/tools/pipeline/check.py" formats || status=$?
fi
for dir in tests plugins; do
  echo "tests/run.sh: neno test $dir"
  set -- test "$here/$dir" --plugins "$here/plugins"
  [ -z "$model" ] || set -- "$@" --model "$model"
  [ -z "${NENO_TEST_TIME:-}" ] || set -- "$@" --time "$NENO_TEST_TIME"
  "$NENO" "$@" || status=$?
done
# plugins/sandbox.test.neno starts the sandbox itself, so a folder run skips it (it cannot run inside the sandbox):
# run it here on its own with the official off switch --direct and a time limit. Every other test stays sandboxed.
set -- test "$here/plugins/sandbox.test.neno" --plugins "$here/plugins" --direct --time "${NENO_TEST_TIME:-300}"
[ -z "$model" ] || set -- "$@" --model "$model"
echo "tests/run.sh: neno test plugins/sandbox.test.neno --direct"
"$NENO" "$@" || status=$?
exit "$status"
