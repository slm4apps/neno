#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Neno one-line install for macOS (Apple silicon) and Linux (x86-64 and arm64):
#
#   curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
#
# No clone and no Rust needed. What it does, in order (nothing else):
#   1. downloads the prebuilt bundle for your machine from the GitHub release and checks its sha256 (BUNDLE_SHA256_* below)
#   2. unpacks it into ~/.neno: bin/ (the neno program), tools/sandbox/, examples/, runtime/ and the licences
#      (Linux: also vendor/ with SQLite, and on x86-64 tools/qemu/ with qemu-aarch64)
#   3. Linux: downloads Zig (the C compiler that links your programs) into ~/.neno/tools/zig and checks its sha256
#   4. downloads the model (about 2 MB) from Hugging Face and checks its sha256 (MODEL_SHA256 below)
#   5. links neno into ~/.local/bin and puts that folder on your PATH (one line in ~/.zshrc, ~/.bash_profile or ~/.bashrc)
# It asks nothing and needs no admin rights. Read the script first: open the URL in a browser.
#
# Run from a clone (./install.sh) it builds the shell with cargo instead of downloading the bundle.
# When the bundle cannot be downloaded it builds from the source of the release tag, if cargo is installed;
# that source download is checked against SOURCE_SHA256 before it is unpacked.
#
# usage: install.sh [--model WEIGHTS.nmw] [--bin DIR] [--shell-archive FILE.tar.gz] [--uninstall] [--help]
#   piped:  curl -fsSL URL | sh -s -- --model PATH/TO/MODEL.nmw
# --model             use this model file instead of downloading one (still checked against MODEL_SHA256)
# --bin DIR           link neno into DIR instead of ~/.local/bin
# --shell-archive     (from a clone) install a prebuilt shell: a .tar.gz with the program `neno` in it,
#                     with a file SHA256SUMS next to it that lists the archive
# --uninstall         remove neno again (see uninstall below)
# Settings: NENO_HOME moves ~/.neno. NENO_NO_MODIFY_PATH=1 leaves your shell files alone.
#   NENO_SKIP_MODEL_CHECK=1 skips the model check, only for developing Neno with your own models.
#   NENO_SKIP_HOST_CHECK=1 skips the machine check, only for developing Neno itself.
# For tests, these point the downloads at another server (every file is still checked against the sha256 below):
#   NENO_RELEASE_BASE  folder that holds neno-VERSION-PLATFORM.tar.gz
#                      (default https://github.com/slm4apps/neno/releases/download/vVERSION)
#   NENO_SOURCE_URL    source tarball of the tag, used when the bundle is unavailable (checked against SOURCE_SHA256)
#   NENO_MODEL_URL     the model file
#   NENO_ZIG_URL       the Zig download (Linux)
set -eu

main() {
  VERSION="0.1.1"
  # sha256 of neno-VERSION-PLATFORM.tar.gz, written by tools/release/bundle.sh
  BUNDLE_SHA256_macos_arm64="ea95608c21f5a26d132d300dfab64edefc64c9ad7ea5f4ac7ced9d5e628c0840"
  BUNDLE_SHA256_linux_x86_64="260a508ea92a89c3a4a85886414763f11d1b1dd764afec94e28ab18eeb355237"
  BUNDLE_SHA256_linux_arm64="44ba503fd8587fb4334f66b7bd16845c8990fe6fed9be5ee89f87e84ba68e8fc"
  # sha256 of neno-VERSION-source.tar.gz (SOURCE_URL below), written by tools/release/source.sh; used only when
  # the bundle cannot be downloaded. Nothing is unpacked or built from a download that was not checked.
  SOURCE_SHA256="b80476a05d5ae35c21a4472619cb19f5cdbcc9bd11fc28ca88cc70f92f4d62da"
  # Zig 0.15.2 from ziglang.org, the C compiler and linker for the programs neno build makes on Linux
  ZIG_VERSION="0.15.2"
  ZIG_SHA256_x86_64="02aa270f183da276e5b5920b1dac44a63f1a49e55050ebde3aecc9eb82f93239"
  ZIG_SHA256_aarch64="958ed7d1e00d0ea76590d27666efbf7a932281b3d7ba0c6b01b0ff26498f667f"
  SQLITE_SHA256="c3408626159420e3096ff78825648787eb92e3e1250ecbae1ea096cfeb1fd782"
  # The model file is named by what it is; the version is only in the tag (resolve/v0.1.1).
  MODEL_URL="${NENO_MODEL_URL:-https://huggingface.co/slm4apps/Neno/resolve/v0.1.1/neno.nmw}"
  MODEL_SHA256="6373141ad1c33c55adfdec3c099d0aaef66050935ed596189e7fa8d6782225cc"
  RELEASE_BASE="${NENO_RELEASE_BASE:-https://github.com/slm4apps/neno/releases/download/v$VERSION}"
  SOURCE_URL="${NENO_SOURCE_URL:-$RELEASE_BASE/neno-$VERSION-source.tar.gz}"
  detect_platform
  BUNDLE_NAME="neno-$VERSION-$PLATFORM.tar.gz"
  PATH_MARK="# added by the Neno installer"

  # downloads are https only, unless a test server is named above
  PROTO="=https"
  if [ -n "${NENO_RELEASE_BASE:-}${NENO_SOURCE_URL:-}${NENO_MODEL_URL:-}${NENO_ZIG_URL:-}" ]; then PROTO="=https,http"; fi

  home="${NENO_HOME:-$HOME/.neno}"
  bin="$HOME/.local/bin"
  model=""
  archive=""
  uninstall=0
  tmp=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --model) [ $# -ge 2 ] || { say_err "--model needs a file name"; exit 2; }; model="$2"; shift 2 ;;
      --shell-archive) [ $# -ge 2 ] || { say_err "--shell-archive needs a file name"; exit 2; }; archive="$2"; shift 2 ;;
      --bin) [ $# -ge 2 ] || { say_err "--bin needs a folder"; exit 2; }; bin="$2"; shift 2 ;;
      --uninstall) uninstall=1; shift ;;
      --help|-h) usage; exit 0 ;;
      *) usage >&2; exit 2 ;;
    esac
  done

  if [ "$uninstall" = 1 ]; then do_uninstall; exit 0; fi

  if [ -z "$PLATFORM" ] && [ "${NENO_SKIP_HOST_CHECK:-0}" != 1 ]; then
    say_err "this installer is for macOS (Apple silicon) and Linux (x86-64 or arm64); on Windows use install.ps1"
    exit 1
  fi

  # clone mode: this file sits in a Neno clone, so the shell is built from it
  here=""
  case "$0" in
    */install.sh|install.sh)
      d="$(cd "$(dirname "$0")" 2>/dev/null && pwd)" || d=""
      if [ -n "$d" ] && [ -f "$d/shell/Cargo.toml" ] && [ -f "$d/tools/sandbox/neno-sandbox" ]; then here="$d"; fi ;;
  esac
  if [ -n "$archive" ] && [ -z "$here" ]; then
    say_err "--shell-archive works from a clone of the repository: ./install.sh --shell-archive FILE.tar.gz"
    exit 2
  fi

  export PATH="$HOME/.cargo/bin:$PATH"
  if [ "$(uname -s)" = Darwin ]; then
    if ! command -v clang >/dev/null 2>&1 && ! command -v cc >/dev/null 2>&1; then
      say_err "a C compiler is needed (neno build links with it): run xcode-select --install, then run this again"
      exit 1
    fi
    if ! xcode-select -p >/dev/null 2>&1; then
      say_err "the Xcode command line tools are needed (neno build links with their C compiler): run xcode-select --install, then run this again"
      exit 1
    fi
  else
    # Linux: the C compiler (Zig) is downloaded below, so curl, tar and xz are what the installer needs
    for t in curl tar xz; do
      command -v "$t" >/dev/null 2>&1 || { say_err "$t is needed to install Neno: install it with your package manager (for example: sudo apt install curl xz-utils), then run this again"; exit 1; }
    done
  fi

  # everything that is given is checked before anything is installed
  if [ -n "$model" ]; then
    [ -f "$model" ] || { say_err "model file not found: $model"; model_help >&2; exit 1; }
    check_model "$model"
  fi
  if [ -n "$archive" ]; then
    [ -f "$archive" ] || { say_err "shell archive not found: $archive"; exit 1; }
    check_archive "$archive"
  fi

  tmp="$(mktemp -d "${TMPDIR:-/tmp}/neno-install.XXXXXX")"
  trap 'rm -rf "$tmp"' EXIT
  trap 'exit 1' INT TERM HUP

  prepare_model

  if [ -n "$here" ]; then
    command -v cargo >/dev/null 2>&1 || { say_err "cargo not found: install Rust from https://rustup.rs and run again"; exit 1; }
    install_tree "$here" 0
  else
    command -v curl >/dev/null 2>&1 || { say_err "curl is needed to download Neno"; exit 1; }
    install_bundle
  fi

  if [ "$(uname -s)" = Linux ]; then install_zig; install_sqlite; build_nonet; fi
  install_model
  link_and_path
}

# the bundle name and checksum for this machine; PLATFORM is empty on a machine there is no bundle for
detect_platform() {
  PLATFORM=""
  case "$(uname -s)/$(uname -m)" in
    Darwin/arm64) PLATFORM="macos-arm64" ;;
    Linux/x86_64) PLATFORM="linux-x86_64" ;;
    Linux/aarch64|Linux/arm64) PLATFORM="linux-arm64" ;;
  esac
  BUNDLE_SHA256=""
  case "$PLATFORM" in
    macos-arm64) BUNDLE_SHA256="$BUNDLE_SHA256_macos_arm64" ;;
    linux-x86_64) BUNDLE_SHA256="$BUNDLE_SHA256_linux_x86_64" ;;
    linux-arm64) BUNDLE_SHA256="$BUNDLE_SHA256_linux_arm64" ;;
  esac
}

say() { printf '%s\n' "neno: $*"; }
say_err() { printf '%s\n' "neno: $*" >&2; }

usage() {
  echo "usage: install.sh [--model WEIGHTS.nmw] [--bin DIR] [--shell-archive FILE.tar.gz] [--uninstall] [--help]"
}

model_help() {
  echo "Download the model file (a .nmw file) from $MODEL_URL, then run: install.sh --model PATH/TO/MODEL.nmw"
}

# curl for downloads: https only (unless a test server is set), retries, time limits
fetch() {
  curl -fsSL --proto "$PROTO" --tlsv1.2 --retry 2 --connect-timeout 20 --max-time 600 -o "$2" "$1"
}

# sha256 of a file, as 64 hex characters
sha256_of() {
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1
  elif command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else say_err "no shasum or sha256sum found: cannot check the file $1"; return 1
  fi
}

# check_model FILE [LABEL]: stops the install unless the file is the published model
check_model() {
  what="${2:-$1}"
  if [ "${NENO_SKIP_MODEL_CHECK:-0}" = 1 ]; then say "NENO_SKIP_MODEL_CHECK=1: the model file was not checked"; return 0; fi
  got="$(sha256_of "$1")" || exit 1
  if [ "$got" != "$MODEL_SHA256" ]; then
    say_err "the model file does not match the published Neno model, so nothing was installed: $what"
    say_err "  expected sha256 $MODEL_SHA256"
    say_err "  found    sha256 $got"
    say_err "Download it again from $MODEL_URL. If it is your own model, NENO_SKIP_MODEL_CHECK=1 installs it without the check."
    exit 1
  fi
  say "model checked: sha256 matches"
}

# check_bundle FILE: stops the install unless the file is the published bundle
check_bundle() {
  got="$(sha256_of "$1")" || exit 1
  if [ "$got" != "$BUNDLE_SHA256" ]; then
    say_err "the download does not match the published checksum, so nothing was installed: $BUNDLE_NAME"
    say_err "  expected sha256 $BUNDLE_SHA256"
    say_err "  found    sha256 $got"
    exit 1
  fi
  say "bundle checked: sha256 matches"
}

# check_archive FILE: the archive must be listed in SHA256SUMS next to it, and match
check_archive() {
  adir="$(cd "$(dirname "$1")" && pwd)"; aname="$(basename "$1")"
  [ -f "$adir/SHA256SUMS" ] || { say_err "SHA256SUMS not found next to $1: the archive cannot be checked, so nothing was installed"; exit 1; }
  want="$(awk -v n="$aname" '{ f = $2; sub(/^\*/, "", f); if (f == n) { print $1; exit } }' "$adir/SHA256SUMS")"
  [ -n "$want" ] || { say_err "$aname is not listed in $adir/SHA256SUMS, so nothing was installed"; exit 1; }
  got="$(sha256_of "$1")" || exit 1
  if [ "$got" != "$want" ]; then
    say_err "the archive does not match SHA256SUMS, so nothing was installed: $1"
    say_err "  expected sha256 $want"
    say_err "  found    sha256 $got"
    exit 1
  fi
  say "archive checked: sha256 matches SHA256SUMS"
}

# check_source FILE: stops the install unless the file is the published source tarball
check_source() {
  got="$(sha256_of "$1")" || exit 1
  if [ "$got" != "$SOURCE_SHA256" ]; then
    say_err "the source download does not match the published checksum, so nothing was installed: $SOURCE_URL"
    say_err "  expected sha256 $SOURCE_SHA256"
    say_err "  found    sha256 $got"
    exit 1
  fi
  say "source checked: sha256 matches"
}

# the prebuilt bundle; when it cannot be downloaded, the source of the tag
install_bundle() {
  say "downloading Neno $VERSION ..."
  if fetch "$RELEASE_BASE/$BUNDLE_NAME" "$tmp/$BUNDLE_NAME" 2>/dev/null; then
    check_bundle "$tmp/$BUNDLE_NAME"
    mkdir "$tmp/bundle"
    tar -xzf "$tmp/$BUNDLE_NAME" -C "$tmp/bundle" || { say_err "could not unpack $BUNDLE_NAME"; exit 1; }
    [ -f "$tmp/bundle/bin/neno" ] && [ -f "$tmp/bundle/tools/sandbox/neno-sandbox" ] || { say_err "the bundle is not complete"; exit 1; }
    place "$tmp/bundle/bin/neno" "$tmp/bundle"
    place_extras "$tmp/bundle"
    place_linux_parts "$tmp/bundle"
    return 0
  fi
  say "the prebuilt bundle is not available, trying the source of v$VERSION"
  command -v cargo >/dev/null 2>&1 || { say_err "could not download $RELEASE_BASE/$BUNDLE_NAME, and cargo is not installed to build from source: install Rust from https://rustup.rs and run again"; exit 1; }
  [ -n "$SOURCE_SHA256" ] || { say_err "the source of v$VERSION has no published checksum, so it is not downloaded and nothing was installed: download the bundle $BUNDLE_NAME from the release, or build from a clone (git clone https://github.com/slm4apps/neno, then ./install.sh)"; exit 1; }
  fetch "$SOURCE_URL" "$tmp/source.tar.gz" || { say_err "could not download the source from $SOURCE_URL"; exit 1; }
  check_source "$tmp/source.tar.gz"
  mkdir "$tmp/source"
  tar -xzf "$tmp/source.tar.gz" -C "$tmp/source" --strip-components 1 || { say_err "could not unpack the source"; exit 1; }
  [ -f "$tmp/source/shell/Cargo.toml" ] || { say_err "the source download is not a Neno source tree"; exit 1; }
  install_tree "$tmp/source" 1
}

# install_tree DIR EXTRAS: build the shell from the source tree DIR and install it (EXTRAS=1: examples, runtime, licences too)
install_tree() {
  tdir="$1"
  if [ -n "$archive" ]; then
    say "unpacking the shell ..."
    mkdir "$tmp/shell"
    tar -xzf "$archive" -C "$tmp/shell" || { say_err "could not unpack $archive"; exit 1; }
    [ -f "$tmp/shell/neno" ] || { say_err "the archive has no program called neno at its top level"; exit 1; }
    shell_bin="$tmp/shell/neno"
  else
    say "building the shell ..."
    # --target-dir keeps the program where this script looks for it, also when CARGO_TARGET_DIR or a cargo config says otherwise
    if ! cargo build --release --manifest-path "$tdir/shell/Cargo.toml" --target-dir "$tdir/shell/target" >"$tmp/cargo.txt" 2>&1; then
      say_err "cargo build failed; its last lines:"
      tail -n 40 "$tmp/cargo.txt" >&2
      exit 1
    fi
    tail -n 1 "$tmp/cargo.txt"
    shell_bin="$tdir/shell/target/release/neno"
  fi
  place "$shell_bin" "$tdir"
  if [ "$2" = 1 ]; then place_extras "$tdir"; fi
}

# place PROGRAM TREE: the program and the sandbox tools of TREE go into the home folder
place() {
  mkdir -p "$home/bin" "$home/tools/sandbox" "$home/models" "$bin"
  cp "$1" "$home/bin/neno"
  cp "$2/tools/sandbox/neno-sandbox" "$2/tools/sandbox/limited.pl" "$2/tools/sandbox/neno.sb" "$home/tools/sandbox/"
  chmod +x "$home/bin/neno" "$home/tools/sandbox/neno-sandbox"
  for f in nonet nonet.c; do
    if [ -f "$2/tools/sandbox/$f" ]; then cp "$2/tools/sandbox/$f" "$home/tools/sandbox/"; fi
  done
  if [ -f "$home/tools/sandbox/nonet" ]; then chmod +x "$home/tools/sandbox/nonet"; fi
}

# place_linux_parts TREE: SQLite source (linked into every Linux program) and qemu-aarch64 (x86-64 Linux), when TREE has them
place_linux_parts() {
  if [ -f "$1/vendor/sqlite3.c" ]; then
    mkdir -p "$home/vendor"
    cp "$1/vendor/sqlite3.c" "$1/vendor/sqlite3.h" "$home/vendor/"
  fi
  if [ -f "$1/tools/qemu/qemu-aarch64" ]; then
    mkdir -p "$home/tools/qemu"
    cp "$1/tools/qemu/"* "$home/tools/qemu/"
    chmod +x "$home/tools/qemu/qemu-aarch64"
  fi
}

# install_zig: Zig is the C compiler and linker for the programs neno build makes on Linux. Downloaded once, sha256 checked.
install_zig() {
  if [ -x "$home/tools/zig/zig" ]; then return 0; fi
  case "$(uname -m)" in
    x86_64) zarch="x86_64"; zsha="$ZIG_SHA256_x86_64" ;;
    *) zarch="aarch64"; zsha="$ZIG_SHA256_aarch64" ;;
  esac
  zurl="${NENO_ZIG_URL:-https://ziglang.org/download/$ZIG_VERSION/zig-$zarch-linux-$ZIG_VERSION.tar.xz}"
  say "downloading Zig $ZIG_VERSION (the C compiler that links your programs, about 50 MB) ..."
  fetch "$zurl" "$tmp/zig.tar.xz" || { say_err "could not download Zig from $zurl"; exit 1; }
  got="$(sha256_of "$tmp/zig.tar.xz")" || exit 1
  if [ "$got" != "$zsha" ]; then
    say_err "the Zig download does not match its published checksum, so nothing was installed"
    say_err "  expected sha256 $zsha"
    say_err "  found    sha256 $got"
    exit 1
  fi
  mkdir -p "$home/tools/zig"
  tar -xJf "$tmp/zig.tar.xz" -C "$home/tools/zig" --strip-components 1 || { say_err "could not unpack Zig"; exit 1; }
  say "Zig installed: $home/tools/zig"
}

# install_sqlite: the bundle carries the SQLite source; an install from a clone or from source downloads it (sha256 checked)
install_sqlite() {
  if [ -f "$home/vendor/sqlite3.c" ]; then return 0; fi
  surl="${NENO_SQLITE_URL:-https://www.sqlite.org/2026/sqlite-amalgamation-3550000.zip}"
  fetch "$surl" "$tmp/sqlite.zip" || { say_err "could not download SQLite from $surl"; exit 1; }
  [ "$(sha256_of "$tmp/sqlite.zip")" = "$SQLITE_SHA256" ] || { say_err "the SQLite download does not match its published checksum, so it was not installed"; exit 1; }
  mkdir -p "$tmp/sqlite" "$home/vendor"
  if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp/sqlite.zip" -d "$tmp/sqlite"
  elif command -v python3 >/dev/null 2>&1; then python3 -m zipfile -e "$tmp/sqlite.zip" "$tmp/sqlite"
  else say_err "unzip is needed to unpack SQLite: install it with your package manager, then run this again"; exit 1; fi
  cp "$tmp/sqlite"/sqlite-amalgamation-*/sqlite3.c "$tmp/sqlite"/sqlite-amalgamation-*/sqlite3.h "$home/vendor/"
}

# build_nonet: the network filter of the sandbox, when the bundle did not bring it (an install from a clone or from source)
build_nonet() {
  if [ -x "$home/tools/sandbox/nonet" ] || [ ! -f "$home/tools/sandbox/nonet.c" ]; then return 0; fi
  "$home/tools/zig/zig" cc -target "$(uname -m)-linux-musl" -O2 -s -o "$home/tools/sandbox/nonet" "$home/tools/sandbox/nonet.c" 2>/dev/null || true
}

# place_extras TREE: examples, runtime sources and licences (a file in the home folder marks them as put there by this script)
place_extras() {
  mkdir -p "$home/examples" "$home/runtime"
  cp -R "$1/examples/." "$home/examples/"
  cp -R "$1/runtime/." "$home/runtime/"
  cp "$1/LICENSE" "$1/THIRD_PARTY_NOTICES.md" "$home/"
  : > "$home/.bundle"
}

# prepare_model: the model is downloaded and checked before anything is installed (model_src: the file to install, or empty)
prepare_model() {
  model_src="$model"
  if [ -z "$model" ] && [ ! -f "$home/models/default.nmw" ]; then
    if command -v curl >/dev/null 2>&1; then
      say "downloading the model (about 2 MB) ..."
      fetch "$MODEL_URL" "$tmp/neno.nmw" || { say_err "the model could not be downloaded. $(model_help)"; exit 1; }
      check_model "$tmp/neno.nmw" "the download"
      model_src="$tmp/neno.nmw"
    else
      say "no model installed yet: neno build needs a model file, and curl was not found to download it. $(model_help)"
    fi
  fi
}

install_model() {
  if [ -n "$model_src" ]; then
    mkdir -p "$home/models"
    cp "$model_src" "$home/models/default.nmw"
    say "model installed: $home/models/default.nmw"
  fi
}

# the file the PATH line goes into, for the shell the user has
profile_file() {
  case "${SHELL:-}" in
    */zsh) echo "$HOME/.zshrc" ;;
    */bash) if [ "$(uname -s)" = Darwin ]; then echo "$HOME/.bash_profile"; else echo "$HOME/.bashrc"; fi ;;
    *) echo "" ;;
  esac
}

# show a path with ~ for the home folder
tilde() { case "$1" in "$HOME"/*) printf '%s\n' "~/${1#"$HOME"/}" ;; *) printf '%s\n' "$1" ;; esac; }

link_and_path() {
  ln -sf "$home/bin/neno" "$bin/neno"
  say "installed in $(tilde "$home")"
  need_new_terminal=0
  case ":$PATH:" in
    *":$bin:"*) ;;
    *)
      rc="$(profile_file)"
      if [ -n "${NENO_NO_MODIFY_PATH:-}" ]; then
        say "left your shell files alone (NENO_NO_MODIFY_PATH is set): run $bin/neno, or add $bin to your PATH"
      elif [ -z "$rc" ]; then
        say "add $bin to your PATH to use the command neno anywhere"
      else
        case "$bin" in "$HOME/.local/bin") pathdir='$HOME/.local/bin' ;; *) pathdir="$bin" ;; esac
        line="export PATH=\"$pathdir:\$PATH\""
        if grep -qsxF "$PATH_MARK" "$rc" 2>/dev/null || grep -qsxF "$line" "$rc" 2>/dev/null; then
          say "$(tilde "$bin") is already set up in $(tilde "$rc")"
        else
          mkdir -p "$(dirname "$rc")"
          printf '\n%s\n%s\n' "$PATH_MARK" "$line" >> "$rc"
          say "added $(tilde "$bin") to your PATH in $(tilde "$rc")"
        fi
        need_new_terminal=1
      fi ;;
  esac
  echo
  if [ "$need_new_terminal" = 1 ]; then echo "Open a new terminal window, then try:"; else echo "Try it:"; fi
  if [ -n "$here" ]; then echo "  neno run --time 15 $(tilde "$here")/examples/hello.neno"
  else echo "  neno run --time 15 $(tilde "$home")/examples/hello.neno"; fi
}

# --uninstall: the link, the folders bin tools models cache vendor in the home folder, and what the bundle put there
# (examples, runtime, the licences), the PATH line this script added, then the home folder itself if it is empty.
# Nothing else in it is touched.
do_uninstall() {
  # only a link that points at this install's program is removed
  if [ -L "$bin/neno" ] && [ "$(readlink "$bin/neno")" = "$home/bin/neno" ]; then rm "$bin/neno"; fi
  for d in bin tools models cache vendor; do
    if [ -d "$home/$d" ] && [ ! -L "$home/$d" ]; then rm -rf "${home:?}/$d"; fi
  done
  if [ -f "$home/.bundle" ]; then
    for d in examples runtime; do
      if [ -d "$home/$d" ] && [ ! -L "$home/$d" ]; then rm -rf "${home:?}/$d"; fi
    done
    rm -f "$home/LICENSE" "$home/THIRD_PARTY_NOTICES.md" "$home/.bundle"
  fi
  rmdir "$home" 2>/dev/null || true
  for rc in "$HOME/.zshrc" "$HOME/.bash_profile" "$HOME/.bashrc"; do
    if [ -f "$rc" ] && [ ! -L "$rc" ] && grep -qxF "$PATH_MARK" "$rc" 2>/dev/null; then
      ut="$(mktemp "${TMPDIR:-/tmp}/neno-rc.XXXXXX")"
      # the line it added (the mark and the export line after it) and the blank line it added in front of them
      awk -v m="$PATH_MARK" '
        function flush() { if (held) { print ""; held = 0 } }
        skip { skip = 0; if (index($0, "export PATH=") == 1) next }
        $0 == m { held = 0; skip = 1; next }
        $0 == "" { flush(); held = 1; next }
        { flush(); print }
        END { flush() }' "$rc" > "$ut"
      cat "$ut" > "$rc"
      rm -f "$ut"
      say "removed the PATH line from $(tilde "$rc")"
    fi
  done
  say "neno removed: the link in $(tilde "$bin") and the install in $(tilde "$home") (your model file too)"
}

main "$@"
