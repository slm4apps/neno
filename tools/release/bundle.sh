#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Builds the bundles that `curl ... | sh` (install.sh) downloads: dist/neno-VERSION-HOST.tar.gz, one per host:
#
#   macos-arm64     a Mac with Apple silicon
#   linux-arm64     Linux on arm64     (static musl program; cross-built from any machine that has the Rust target)
#   linux-x86_64    Linux on x86-64    (static musl program if the Rust target is installed, else built on an x86-64 Linux)
#
# What is inside (0.2 has no C anywhere, so no C runtime and no compiler is needed on the user's machine):
#   bin/neno              the shell, a cargo release build
#   tools/sandbox/        neno-sandbox, limited.pl, neno.sb
#   plugins/              the Neno plugins (plugins02/*.neno without the *.test.neno files); install.sh puts them in ~/.neno/plugins
#   examples/             the example apps
#   LICENSE, THIRD_PARTY_NOTICES.md
# No model and nothing private. Upload the files to the GitHub release of the tag, together with the model
# (neno.nmw and config.json) on Hugging Face under the same tag.
# Each run writes the sha256 of its bundle into install.sh (the line BUNDLE_SHA256_HOST=...), so install.sh always
# matches the files you upload. Build all three, then check `git diff install.sh`.
#
# usage: tools/release/bundle.sh [--host HOST]... [--all] [VERSION]
#   default host: this machine. --all: every host this machine can build, and what is missing for the others.
#   cargo: $CARGO, else ~/.cargo/bin/cargo, else the PATH. Needs git only when the folder is a git checkout.
set -eu
export COPYFILE_DISABLE=1      # no macOS extended attributes in the tar files
here="$(cd "$(dirname "$0")/../.." && pwd)"
ver="0.2.0"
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
out="$here/dist"
cargo="${CARGO:-$HOME/.cargo/bin/cargo}"
[ -x "$cargo" ] || cargo="$(command -v cargo || true)"
[ -n "$cargo" ] || { echo "cargo not found (looked in \$CARGO, ~/.cargo/bin and the PATH)" >&2; exit 1; }
cargo_dir="$(dirname "$cargo")"
export PATH="$cargo_dir:$PATH"
os="$(uname -s)"; arch="$(uname -m)"
this=""
case "$os-$arch" in
  Darwin-arm64) this=macos-arm64 ;;
  Linux-aarch64|Linux-arm64) this=linux-arm64 ;;
  Linux-x86_64|Linux-amd64) this=linux-x86_64 ;;
esac

# plan HOST: sets triple and lflags (the Rust target and linker flags), or sets why to what is missing and returns 1
have_target() { [ -d "$(rustc --print target-libdir --target "$1" 2>/dev/null)" ]; }
plan() {
  triple=""; lflags=""; why=""
  case "$1" in
    macos-arm64)
      [ "$this" = macos-arm64 ] || { why="a Mac with Apple silicon (the program is signed and linked with the Mac tools)"; return 1; }
      triple=""; lflags="" ;;
    linux-arm64)
      if [ "$this" = linux-arm64 ] && ! have_target aarch64-unknown-linux-musl; then triple=""; lflags=""
      elif have_target aarch64-unknown-linux-musl; then triple=aarch64-unknown-linux-musl; lflags="-C linker=rust-lld -C link-self-contained=yes"
      else why="the Rust target aarch64-unknown-linux-musl (rustup target add aarch64-unknown-linux-musl)"; return 1; fi ;;
    linux-x86_64)
      if have_target x86_64-unknown-linux-musl; then triple=x86_64-unknown-linux-musl; lflags="-C linker=rust-lld -C link-self-contained=yes"
      elif [ "$this" = linux-x86_64 ]; then triple=""; lflags=""
      else why="an x86-64 Linux machine (build there: bundle.sh --host linux-x86_64), or the Rust target x86_64-unknown-linux-musl (rustup target add x86_64-unknown-linux-musl)"; return 1; fi ;;
    *) why="a known host name"; return 1 ;;
  esac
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
  echo "building the shell for $host ..."
  # --remap-path-prefix keeps the build machine's paths out of the program
  flags="--remap-path-prefix=$here=/neno --remap-path-prefix=$HOME=/home -C strip=symbols $lflags"
  targ=""; rel="release"
  if [ -n "$triple" ]; then targ="--target $triple"; rel="$triple/release"; fi
  # shellcheck disable=SC2086
  RUSTFLAGS="$flags" "$cargo" build --release --locked --manifest-path "$here/shell/Cargo.toml" --target-dir "$work/target-$host" $targ >"$work/cargo-$host.txt" 2>&1 \
    || { echo "cargo build failed; its last lines:" >&2; tail -n 20 "$work/cargo-$host.txt" >&2; exit 1; }
  cp "$work/target-$host/$rel/neno" "$stage/bin/neno"
  cp "$here/tools/sandbox/neno-sandbox" "$here/tools/sandbox/limited.pl" "$here/tools/sandbox/neno.sb" "$stage/tools/sandbox/"
  mkdir -p "$stage/plugins"
  for f in "$here"/plugins02/*.neno; do
    case "$f" in *.test.neno) continue ;; esac
    cp "$f" "$stage/plugins/"
  done
  chmod 755 "$stage/bin/neno" "$stage/tools/sandbox/neno-sandbox"
  cp "$here/LICENSE" "$here/THIRD_PARTY_NOTICES.md" "$stage/"
  while IFS= read -r f; do
    mkdir -p "$stage/$(dirname "$f")"
    cp "$here/$f" "$stage/$f"
  done < "$work/files2.txt"
  # a program that is not static needs the system C library of the machine that runs it: say which version it asks for
  if [ "$host" = linux-x86_64 ] && [ -z "$triple" ] && command -v objdump >/dev/null 2>&1; then
    g="$(objdump -T "$stage/bin/neno" | grep -o 'GLIBC_[0-9.]*' | sort -t_ -k2 -V | tail -n 1)"
    echo "note: dynamic program, needs $g or newer on the user's machine (install the musl target for a static one)"
  fi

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
[ -z "$missing" ] || { echo "not built:$missing" >&2; [ "$built" -gt 0 ] || exit 1; }
