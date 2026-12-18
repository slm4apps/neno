#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Builds the bundle that the one-line installer downloads:
#   dist/neno-VERSION-macos-arm64.tar.gz      (install.sh)
#   dist/neno-VERSION-linux-x86_64.tar.gz     (install.sh)
#   dist/neno-VERSION-linux-arm64.tar.gz      (install.sh)
#   dist/neno-VERSION-windows-x86_64.zip      (install.ps1)
#
#   bin/neno              the shell, a cargo release build (neno.exe on Windows)
#   tools/sandbox/        neno-sandbox, limited.pl, neno.sb (macOS); also nonet and nonet.c (Linux)
#   tools/qemu/           qemu-aarch64, a static build that starts the arm64 programs (Linux x86-64 only)
#   vendor/               sqlite3.c and sqlite3.h from the SQLite amalgamation (Linux and Windows; the programs link it in)
#   runtime/              the C runtime sources
#   examples/             the example apps
#   LICENSE, THIRD_PARTY_NOTICES.md
# No model and nothing private. Upload the files to the GitHub release of the tag.
# Prints the sha256 and the line to paste into install.sh / install.ps1.
#
# usage: tools/release/bundle.sh [VERSION] [PLATFORM]
#   VERSION   default 0.1.1
#   PLATFORM  macos-arm64 | linux-x86_64 | linux-arm64 | windows-x86_64   (default: this machine's own)
# A bundle for another platform than this machine's own is cross built and needs Zig as the linker and C compiler
# (ZIG=/path/to/zig, or zig on the PATH) and the Rust target installed:
#   linux-arm64 from Linux x86-64: rustup target add aarch64-unknown-linux-musl
#   windows-x86_64 from Linux:     rustup target add x86_64-pc-windows-gnullvm
# Needs cargo and git; the Linux and Windows bundles also need curl and unzip (or python3), ar and tar with xz.
set -eu
here="$(cd "$(dirname "$0")/.." && cd .. && pwd)"
ver="${1:-0.1.1}"
out="$here/dist"
os="$(uname -s)"; mach="$(uname -m)"
case "$os/$mach" in
  Darwin/arm64) host=macos-arm64 ;;
  Linux/x86_64) host=linux-x86_64 ;;
  Linux/aarch64|Linux/arm64) host=linux-arm64 ;;
  *) host="" ;;
esac
plat="${2:-$host}"
[ -n "$plat" ] || { echo "unknown machine $os/$mach: name the platform: macos-arm64, linux-x86_64, linux-arm64 or windows-x86_64" >&2; exit 1; }
case "$plat" in
  macos-arm64|linux-x86_64|linux-arm64) name="neno-$ver-$plat.tar.gz" ;;
  windows-x86_64) name="neno-$ver-$plat.zip" ;;
  *) echo "unknown platform $plat" >&2; exit 1 ;;
esac
if [ "$plat" = macos-arm64 ] && [ "$host" != macos-arm64 ]; then echo "the macOS bundle is built on a Mac with Apple silicon" >&2; exit 1; fi
cargo="${CARGO:-$HOME/.cargo/bin/cargo}"
[ -x "$cargo" ] || cargo="$(command -v cargo || true)"
[ -n "$cargo" ] || { echo "cargo not found" >&2; exit 1; }

# pinned downloads (sha256 checked)
SQLITE_URL="https://www.sqlite.org/2026/sqlite-amalgamation-3550000.zip"
SQLITE_SHA256="c3408626159420e3096ff78825648787eb92e3e1250ecbae1ea096cfeb1fd782"
QEMU_URL="https://deb.debian.org/debian/pool/main/q/qemu/qemu-user-static_7.2+dfsg-7+deb12u18+b3_amd64.deb"
QEMU_SHA256="c3e3ba2bd87f8c5b9a5da5ef21b5a3b82d7c63b89dd448d9ddaa4eabc5b6e402"

sha256_of() { if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1; else sha256sum "$1" | cut -d' ' -f1; fi; }
download() { # URL SHA256 FILE
  curl -fsSL --retry 2 --max-time 600 -o "$3" "$1"
  [ "$(sha256_of "$3")" = "$2" ] || { echo "the download does not match its pinned sha256: $1" >&2; exit 1; }
}

work="$(mktemp -d "${TMPDIR:-/tmp}/neno-bundle.XXXXXX")"
trap 'rm -rf "$work"' EXIT
stage="$work/stage"
mkdir -p "$stage/bin" "$stage/tools/sandbox" "$out"

# the Rust target and linker for this platform
rtarget=""; zig="${ZIG:-$(command -v zig || true)}"
cargo_env=()
exe=neno
case "$plat" in
  linux-arm64) [ "$host" = linux-arm64 ] || rtarget=aarch64-unknown-linux-musl ;;
  linux-x86_64) [ "$host" = linux-x86_64 ] || { echo "the linux-x86_64 bundle is built on Linux x86-64" >&2; exit 1; } ;;
  windows-x86_64) rtarget=x86_64-pc-windows-gnullvm; exe=neno.exe ;;
esac
if [ -n "$rtarget" ]; then
  [ -n "$zig" ] || { echo "a cross build needs Zig: set ZIG=/path/to/zig" >&2; exit 1; }
  case "$rtarget" in
    aarch64-unknown-linux-musl) ztarget=aarch64-linux-musl; zextra=""; var=CARGO_TARGET_AARCH64_UNKNOWN_LINUX_MUSL_LINKER ;;
    x86_64-pc-windows-gnullvm) ztarget=x86_64-windows-gnu; zextra="-lunwind -Wl,/Brepro"; var=CARGO_TARGET_X86_64_PC_WINDOWS_GNULLVM_LINKER ;;
  esac
  # rustc passes some arguments that Zig's linker does not know, or has under another name: the wrapper fixes them
  # (--fix-cortex-a53-843419, -nolibc, --unwindlib: dropped; -lunwind added for Windows; -lsynchronization is Zig's api-ms-win-core-synch-l1-2-0; -lmsvcrt: dropped, Zig links the C library)
  cat > "$work/linker.sh" <<WRAP
#!/bin/sh
for a; do shift; case "\$a" in
  *fix-cortex-a53-843419*|-lmsvcrt|-nolibc|--unwindlib=*) ;;
  -lsynchronization) set -- "\$@" -lapi-ms-win-core-synch-l1-2-0 ;;
  *) set -- "\$@" "\$a" ;;
esac; done
exec "$zig" cc -target $ztarget "\$@" $zextra
WRAP
  chmod +x "$work/linker.sh"
  cargo_env=("$var=$work/linker.sh")
fi

echo "building the shell ($plat) ..."
# --remap-path-prefix keeps the build machine's paths out of the program
# a cross build lets Zig supply the C start-up files (-C link-self-contained=no)
rflags="--remap-path-prefix=$here=/neno --remap-path-prefix=$HOME=/home -C strip=symbols"
[ -z "$rtarget" ] || rflags="$rflags -C link-self-contained=no"
env "${cargo_env[@]+${cargo_env[@]}}" RUSTFLAGS="$rflags" \
  "$cargo" build --release --locked --manifest-path "$here/shell/Cargo.toml" --target-dir "$work/target" ${rtarget:+--target $rtarget} >"$work/cargo.txt" 2>&1 \
  || { echo "cargo build failed; its last lines:" >&2; tail -n 20 "$work/cargo.txt" >&2; exit 1; }
cp "$work/target/${rtarget:+$rtarget/}release/$exe" "$stage/bin/$exe"
chmod 755 "$stage/bin/$exe"
cp "$here/LICENSE" "$here/THIRD_PARTY_NOTICES.md" "$stage/"

case "$plat" in
  macos-arm64)
    cp "$here/tools/sandbox/neno-sandbox" "$here/tools/sandbox/limited.pl" "$here/tools/sandbox/neno.sb" "$stage/tools/sandbox/"
    chmod 755 "$stage/tools/sandbox/neno-sandbox" ;;
  linux-*)
    cp "$here/tools/sandbox/neno-sandbox" "$here/tools/sandbox/limited.pl" "$here/tools/sandbox/neno.sb" "$here/tools/sandbox/nonet.c" "$stage/tools/sandbox/"
    chmod 755 "$stage/tools/sandbox/neno-sandbox"
    # nonet: the seccomp filter that refuses outbound connections; built for the machine the program runs on
    case "$plat" in linux-x86_64) ccn="x86_64-linux-musl" ;; *) ccn="aarch64-linux-musl" ;; esac
    if [ -n "$zig" ]; then "$zig" cc -target "$ccn" -O2 -s -o "$stage/tools/sandbox/nonet" "$here/tools/sandbox/nonet.c"
    elif [ "$plat" = "$host" ]; then cc -O2 -s -o "$stage/tools/sandbox/nonet" "$here/tools/sandbox/nonet.c"
    else echo "building nonet needs Zig (ZIG=...)" >&2; exit 1; fi
    chmod 755 "$stage/tools/sandbox/nonet" ;;
  windows-x86_64) rmdir "$stage/tools/sandbox" "$stage/tools" ;;
esac

case "$plat" in
  linux-*|windows-*)
    echo "fetching SQLite ..."
    download "$SQLITE_URL" "$SQLITE_SHA256" "$work/sqlite.zip"
    mkdir -p "$work/sqlite" "$stage/vendor"
    if command -v unzip >/dev/null 2>&1; then unzip -qo "$work/sqlite.zip" -d "$work/sqlite"; else python3 -m zipfile -e "$work/sqlite.zip" "$work/sqlite"; fi
    cp "$work/sqlite"/sqlite-amalgamation-*/sqlite3.c "$work/sqlite"/sqlite-amalgamation-*/sqlite3.h "$stage/vendor/" ;;
esac
if [ "$plat" = linux-x86_64 ]; then
  echo "fetching qemu ..."
  download "$QEMU_URL" "$QEMU_SHA256" "$work/qemu.deb"
  mkdir -p "$work/qemu" "$stage/tools/qemu"
  ( cd "$work/qemu" && ar x ../qemu.deb && tar -xJf data.tar.xz ./usr/bin/qemu-aarch64-static ./usr/share/doc/qemu-user-static/copyright )
  cp "$work/qemu/usr/bin/qemu-aarch64-static" "$stage/tools/qemu/qemu-aarch64"
  cp "$work/qemu/usr/share/doc/qemu-user-static/copyright" "$stage/tools/qemu/COPYRIGHT"
  printf 'qemu-aarch64 is QEMU (GPL version 2) as built by Debian: %s\nSource: https://sources.debian.org/src/qemu/ (version 1:7.2+dfsg-7+deb12u18)\n' "$QEMU_URL" > "$stage/tools/qemu/SOURCE"
  chmod 755 "$stage/tools/qemu/qemu-aarch64"
fi

# runtime and examples: tracked files only (same rule as stage.sh: examples/test001.neno stays private)
( cd "$here" && git ls-files runtime examples | grep -v '^examples/test001\.neno$' ) > "$work/files.txt"
while IFS= read -r f; do
  mkdir -p "$stage/$(dirname "$f")"
  cp "$here/$f" "$stage/$f"
done < "$work/files.txt"

# same bytes every time: fixed time stamp, owner and order, no gzip name or time
find "$stage" -exec touch -t 202601010000 {} +
( cd "$stage" && find . -type f | LC_ALL=C sort | sed 's|^\./||' ) > "$work/list.txt"
case "$plat" in
  windows-x86_64)
    rm -f "$out/$name"
    python3 - "$stage" "$work/list.txt" "$out/$name" <<'PY'
import sys, zipfile
stage, lst, out = sys.argv[1:4]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for rel in open(lst).read().split("\n"):
        if not rel:
            continue
        info = zipfile.ZipInfo(rel, (2026, 1, 1, 0, 0, 0))
        info.create_system = 3
        info.external_attr = (0o755 if rel.endswith(".exe") else 0o644) << 16
        info.compress_type = zipfile.ZIP_DEFLATED
        z.writestr(info, open(stage + "/" + rel, "rb").read(), zipfile.ZIP_DEFLATED, 9)
PY
    ;;
  *)
    # GNU tar and bsdtar spell the owner options differently
    if tar --version 2>/dev/null | grep -qi gnu; then own=(--owner=0 --group=0 --numeric-owner --format=ustar); else own=(--format ustar --uid 0 --gid 0 --uname root --gname root); fi
    tar "${own[@]}" -cf - -C "$stage" -T "$work/list.txt" | gzip -n -9 > "$out/$name" ;;
esac

sha="$(sha256_of "$out/$name")"
var="BUNDLE_SHA256_$(echo "$plat" | tr '-' '_')"
echo "built:  $out/$name ($(wc -c < "$out/$name" | tr -d ' ') bytes)"
echo "sha256: $sha"
echo "paste into the installer:"
echo "  $var=\"$sha\""
