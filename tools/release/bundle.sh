#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Builds the bundles that `curl ... | sh` (install.sh) downloads: dist/neno-VERSION-HOST.tar.gz, one per host:
#
#   macos-arm64     a Mac with Apple silicon
#   linux-arm64     Linux on arm64     (static musl program; cross-built from any machine that has the Rust target)
#   linux-x86_64    Linux on x86-64    (static musl program if the Rust target is installed, else built on an x86-64 Linux)
#
# What is inside (0.2 has no C anywhere, so no C runtime and no compiler is needed on the user's machine):
#   bin/neno, bin/neno-build, bin/neno-engine   the programs of the release, built by Neno (tools/release/build.neno)
#   tools/sandbox/        neno-sandbox, limited.pl, neno.sb
#   assets/               native.txt and the finished boxy-HOST and lint-HOST programs: `neno` finds them next to bin/ (the folder of its own version), no NENO_ASSETS needed
#   templates/new/        the starter files of `neno new` (found the same way)
#   plugins/              the Neno plugins (plugins/*.neno without the *.test.neno files) and their tables abi.txt, groups.txt, linkops.txt, validate.txt; install.sh puts them in ~/.neno/plugins
#   examples/             the example apps
#   LICENSE, THIRD_PARTY_NOTICES.md
# No model and nothing private. Upload the files to the GitHub release of the tag, together with the model
# (neno.nmw and config.json) on Hugging Face under the same tag.
# Each run writes the sha256 of its bundle into install.sh (the line BUNDLE_SHA256_HOST=...), so install.sh always
# matches the files you upload. Build all three, then check `git diff install.sh`.
#
# Each run also writes dist/SHA256SUMS: one line for every neno-*.tar.gz in dist/ (of every version built there), and a line for
# neno.nmw when NENO_MODEL_FILE names the release's model file. `neno update` and `install.sh --version` check what they download
# against that file, so upload it to the release together with the bundles. NENO_DIST_DIR writes into another folder than dist/.
#
# usage: tools/release/bundle.sh [--host HOST]... [--all] [VERSION]
#   default host: this machine. --all: every host this machine can build, and what is missing for the others.
#   The programs come from the release tool: build it (`neno build tools/release/build.neno -o release`), run it (`release --out DIR --stage0 PATH --model M.nmw --plugins plugins --engine PATH --host TARGET --target TARGET ...`),
#   and give the folder to this script as NENO_RELEASE_DIR (DIR/release, which holds TARGET/bin/neno for the targets macos-arm64, linux-arm64 and linux-x86). The release tool only packs a target whose three builds are equal.
#   Needs git only when the folder is a git checkout.
set -eu
export COPYFILE_DISABLE=1      # no macOS extended attributes in the tar files
here="$(cd "$(dirname "$0")/../.." && pwd)"
ver="0.2.2"
hosts=""
all=0
while [ $# -gt 0 ]; do
  case "$1" in
    --host) [ $# -ge 2 ] || { echo "--host needs macos-arm64, linux-arm64 or linux-x86_64" >&2; exit 2; }; hosts="$hosts $2"; shift 2 ;;
    --all) all=1; shift ;;
    -*) echo "usage: bundle.sh [--host HOST]... [--all] [VERSION]" >&2; exit 2 ;;
    *) ver="$1"; shift ;;
  esac
done
out="${NENO_DIST_DIR:-$here/dist}"
rel="${NENO_RELEASE_DIR:-$here/dist/release}"
os="$(uname -s)"; arch="$(uname -m)"
this=""
case "$os-$arch" in
  Darwin-arm64) this=macos-arm64 ;;
  Linux-aarch64|Linux-arm64) this=linux-arm64 ;;
  Linux-x86_64|Linux-amd64) this=linux-x86_64 ;;
esac

# plan HOST: sets tdir (the release tool's name of the target) or sets why and returns 1 when the release tool did not make it
plan() {
  tdir=""; why=""
  case "$1" in
    macos-arm64) tdir=macos-arm64 ;;
    linux-arm64) tdir=linux-arm64 ;;
    linux-x86_64) tdir=linux-x86 ;;
    *) why="a known host name"; return 1 ;;
  esac
  [ -x "$rel/$tdir/bin/neno" ] && [ -x "$rel/$tdir/bin/neno-build" ] && [ -x "$rel/$tdir/bin/neno-engine" ] || { why="the release tool's folder $rel/$tdir/bin (run tools/release/build.neno for $tdir; NENO_RELEASE_DIR names the folder)"; return 1; }
}

if [ "$all" = 1 ]; then hosts="macos-arm64 linux-arm64 linux-x86_64"; fi
[ -n "$hosts" ] || hosts="$this"
[ -n "$hosts" ] || { echo "this machine ($os $arch) is not a Neno host: use --host" >&2; exit 1; }

shacmd() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }

work="$(mktemp -d "${TMPDIR:-/tmp}/neno-bundle.XXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$out"

# the files of examples/: tracked files in a git checkout, else every file; examples/test001.neno stays private
if git -C "$here" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  ( cd "$here" && git ls-files examples ) > "$work/files.txt"
else
  ( cd "$here" && find examples -type f ! -name '.*' ! -path '*/node_modules/*' ) | LC_ALL=C sort > "$work/files.txt"
fi
grep -v '^examples/test001\.neno$' "$work/files.txt" > "$work/files2.txt" || true

built=0; missing=""
for host in $hosts; do
  if ! plan "$host"; then
    echo "skipped $host: this machine needs $why" >&2; missing="$missing $host"; continue
  fi
  name="neno-$ver-$host.tar.gz"
  stage="$work/stage-$host"
  mkdir -p "$stage/bin" "$stage/tools/sandbox"
  echo "packing the programs of $host from $rel/$tdir/bin ..."
  cp "$rel/$tdir/bin/neno" "$rel/$tdir/bin/neno-build" "$rel/$tdir/bin/neno-engine" "$stage/bin/"
  cp "$here/tools/sandbox/neno-sandbox" "$here/tools/sandbox/limited.pl" "$here/tools/sandbox/neno.sb" "$stage/tools/sandbox/"
  mkdir -p "$stage/plugins"
  for f in "$here"/plugins/*.neno; do
    case "$f" in *.test.neno) continue ;; esac
    cp "$f" "$stage/plugins/"
  done
  # the tables the compiler reads from the plugins folder (the chunk table, groups, link ops, the validator's name rules)
  cp "$here/plugins/abi.txt" "$here/plugins/groups.txt" "$here/plugins/linkops.txt" "$here/plugins/validate.txt" "$stage/plugins/"
  # the engine program is a program of the target it runs on: the release tool packs each target's own (build.neno --engines DIR); refuse a file that is not of this target
  magic="$(head -c 4 "$stage/bin/neno-engine" | od -An -tx1 | tr -d ' \n')"
  case "$tdir:$magic" in
    macos-arm64:cffaedfe|linux-arm64:7f454c46|linux-x86:7f454c46) ;;
    *) echo "the engine program in $rel/$tdir/bin is not a $tdir program (starts with $magic)" >&2; exit 1 ;;
  esac
  mach="$(head -c 20 "$stage/bin/neno-engine" | od -An -tx1 | tr -d ' \n')"
  case "$tdir:$(echo "$mach" | cut -c37-40):$(echo "$mach" | cut -c9-16)" in linux-arm64:b700:*|linux-x86:3e00:*|macos-arm64:*:0c000001) ;; *) echo "the engine program in $rel/$tdir/bin is built for another machine (header $mach)" >&2; exit 1 ;; esac
  # the files that come with the compiler: native.txt, this host's boxy and lint programs, the starter files of `neno new`
  mkdir -p "$stage/assets" "$stage/templates"
  for f in native.txt "boxy-$tdir" "lint-$tdir"; do
    [ -f "$here/assets/$f" ] || { echo "assets/$f is missing" >&2; exit 1; }
    cp "$here/assets/$f" "$stage/assets/$f"
  done
  chmod 755 "$stage/assets/boxy-$tdir" "$stage/assets/lint-$tdir"
  cp -R "$here/templates/new" "$stage/templates/new"
  chmod 755 "$stage/bin/neno" "$stage/bin/neno-build" "$stage/bin/neno-engine" "$stage/tools/sandbox/neno-sandbox"
  cp "$here/LICENSE" "$here/THIRD_PARTY_NOTICES.md" "$stage/"
  while IFS= read -r f; do
    mkdir -p "$stage/$(dirname "$f")"
    cp "$here/$f" "$stage/$f"
  done < "$work/files2.txt"
  # same bytes every time: fixed time stamp, owner and order, no gzip name or time
  find "$stage" -exec touch -t 202601010000 {} +
  ( cd "$stage" && find . -type f | LC_ALL=C sort | sed 's|^\./||' ) > "$work/list-$host.txt"
  if tar --version 2>/dev/null | grep -qi gnu; then
    tar --format=ustar --owner=0 --group=0 --numeric-owner -cf - -C "$stage" -T "$work/list-$host.txt" | gzip -n -9 > "$out/$name"
  else
    tar --format ustar --uid 0 --gid 0 --uname root --gname root -cf - -C "$stage" -T "$work/list-$host.txt" | gzip -n -9 > "$out/$name"
  fi
  sha="$(shacmd "$out/$name")"
  echo "built:  $out/$name ($(wc -c < "$out/$name" | tr -d ' ') bytes)"
  echo "sha256: $sha"
  # write the sha into install.sh (BUNDLE_SHA256_macos_arm64=..., BUNDLE_SHA256_linux_arm64=..., BUNDLE_SHA256_linux_x86_64=...)
  var="BUNDLE_SHA256_$(echo "$host" | tr '-' '_')"
  inst="${NENO_INSTALL_SH:-$here/install.sh}"
  if [ -f "$inst" ] && grep -q "^  $var=" "$inst"; then
    sed "s|^  $var=.*|  $var=\"$sha\"|" "$inst" > "$work/install.new" && cat "$work/install.new" > "$inst"
    echo "wrote $var into $inst"
  else
    echo "paste into install.sh:  $var=\"$sha\""
  fi
  built=$((built + 1))
done
# SHA256SUMS of everything in the folder (bundles of every version; the model when NENO_MODEL_FILE names it)
if [ "$built" -gt 0 ]; then
  ( cd "$out" && : > "$work/SHA256SUMS" && for f in neno-*.tar.gz; do printf '%s  %s\n' "$(shacmd "$f")" "$f" >> "$work/SHA256SUMS"; done )
  if [ -n "${NENO_MODEL_FILE:-}" ]; then printf '%s  neno.nmw\n' "$(shacmd "$NENO_MODEL_FILE")" >> "$work/SHA256SUMS"; fi
  cat "$work/SHA256SUMS" > "$out/SHA256SUMS"
  echo "wrote $out/SHA256SUMS"
fi
[ -z "$missing" ] || { echo "not built:$missing" >&2; [ "$built" -gt 0 ] || exit 1; }
