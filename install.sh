#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Neno one-line install for macOS on Apple silicon, Linux on arm64 and Linux on x86-64:
#
#   curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
#
# Needs curl (or wget) and tar, nothing else: no clone, no compiler. What it does, in order (nothing else):
#   1. downloads the prebuilt bundle of your system from the GitHub release and checks its sha256 (BUNDLE_SHA256_* below)
#   2. unpacks it into ~/.neno/versions/X.Y.Z/ (one folder per release, so versions sit side by side): bin/ (the neno program),
#      tools/sandbox/, plugins/ (the Neno plugins that `use the NAME plugin` finds: terminal, json, test and the rest),
#      examples/ and the licences; ~/.neno/bin/neno is a link to the active version (`neno update`, `neno versions`,
#      `neno use X.Y.Z` and `neno remove X.Y.Z` manage them later)
#   3. downloads the model (about 2 MB) from Hugging Face and checks its sha256 (MODEL_SHA256 below); it also fetches the
#      model's config.json once and throws it away (Hugging Face counts downloads by that file)
#   4. links neno into ~/.local/bin and puts that folder on your PATH (one line in ~/.zshrc, ~/.bash_profile or ~/.bashrc)
# It asks nothing and needs no admin rights. Read the script first: open the URL in a browser.
# Windows: run Neno inside WSL (Ubuntu) and use this script there.
#
# Run from a clone (./install.sh) it installs a neno program that Neno built (tools/release/build.neno) instead of downloading
# the bundle: --shell-archive FILE.tar.gz, or the folder NENO_RELEASE_DIR (TARGET/bin/neno inside it). A clone holds no program.
#
# usage: install.sh [--version X.Y.Z] [--model WEIGHTS.nmw] [--bin DIR] [--shell-archive FILE.tar.gz] [--uninstall] [--help]
#   piped:  curl -fsSL URL | sh -s -- --model PATH/TO/MODEL.nmw
# --version X.Y.Z     install that release (default, and NENO_VERSION: the release this script was published with). Another
#                     release than the script's own is checked against the SHA256SUMS of that release (bundle and model).
# --model             use this model file instead of downloading one (still checked against MODEL_SHA256)
# --bin DIR           link neno into DIR instead of ~/.local/bin
# --shell-archive     (from a clone) install a prebuilt program: a .tar.gz with the program `neno` in it,
#                     with a file SHA256SUMS next to it that lists the archive. Without it a clone uses
#                     NENO_RELEASE_DIR/TARGET/bin/neno (TARGET: macos-arm64, linux-arm64, linux-x86)
# --uninstall         remove neno again (see uninstall below)
# Settings: NENO_HOME moves ~/.neno. NENO_VERSION is the same as --version. NENO_NO_MODIFY_PATH=1 leaves your shell files alone.
#   NENO_SKIP_MODEL_CHECK=1 skips the model check, only for developing Neno with your own models.
#   NENO_SKIP_HOST_CHECK=1 skips the system check, only for developing Neno itself.
# For tests, these point the downloads at another server (every file is still checked against the sha256 below):
#   NENO_RELEASE_BASE  folder that holds neno-VERSION-HOST.tar.gz (HOST: macos-arm64, linux-arm64, linux-x86_64), SHA256SUMS
#                      (also read by `neno update`: with neno.nmw listed), releases.atom and changelog-VERSION.md
#                      (default https://github.com/slm4apps/neno/releases/download/vVERSION)
#   NENO_MODEL_URL     the model file
#   NENO_CONFIG_URL    the model's config.json (with NENO_MODEL_URL set, only fetched when this is set too)
set -eu

main() {
  EMBEDDED_VERSION="0.2.2"
  VERSION="${NENO_VERSION:-$EMBEDDED_VERSION}"
  # sha256 of neno-VERSION-HOST.tar.gz for each system, written by tools/release/bundle.sh (one run per system)
  BUNDLE_SHA256_macos_arm64="f55ffa3faf28b5cbd018987c822e207b1d8f6a2e76def26bb788da27669eeb2b"
  BUNDLE_SHA256_linux_arm64="a55289a69992d6990129b62589f3cb0adc03129d16de0d41397709eb870092eb"
  BUNDLE_SHA256_linux_x86_64="31c0d9a49773f57fe4d4643a104880c90e44ae09bf4abe0db7f3d0d402ce73d6"
  # sha256 of the model file of the script's own release (another release: from its SHA256SUMS)
  MODEL_SHA256="40cee7c48a3a9791e91711c0619c61fb712cc3487be1c026251cdb0f6705e2d9"
  PATH_MARK="# added by the Neno installer"
  # downloads are https only, unless a test server is named below
  PROTO="=https"
  if [ -n "${NENO_RELEASE_BASE:-}${NENO_MODEL_URL:-}${NENO_CONFIG_URL:-}" ]; then PROTO="=https,http"; fi

  home="${NENO_HOME:-$HOME/.neno}"
  bin="$HOME/.local/bin"
  model=""
  archive=""
  uninstall=0
  tmp=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || { say_err "--version needs a version, like 0.2.1"; exit 2; }; VERSION="$2"; shift 2 ;;
      --model) [ $# -ge 2 ] || { say_err "--model needs a file name"; exit 2; }; model="$2"; shift 2 ;;
      --shell-archive) [ $# -ge 2 ] || { say_err "--shell-archive needs a file name"; exit 2; }; archive="$2"; shift 2 ;;
      --bin) [ $# -ge 2 ] || { say_err "--bin needs a folder"; exit 2; }; bin="$2"; shift 2 ;;
      --uninstall) uninstall=1; shift ;;
      --help|-h) usage; exit 0 ;;
      *) usage >&2; exit 2 ;;
    esac
  done

  if [ "$uninstall" = 1 ]; then do_uninstall; exit 0; fi

  case "$VERSION" in
    *[!0-9.]*|""|.*|*.|*..*|*.*.*.*) say_err "\"$VERSION\" is not a version: write it as X.Y.Z, for example 0.2.1"; exit 2 ;;
    *.*.*) ;;
    *) say_err "\"$VERSION\" is not a version: write it as X.Y.Z, for example 0.2.1"; exit 2 ;;
  esac
  # The model file is named by what it is; the version is only in the tag (resolve/vX.Y.Z).
  MODEL_URL="${NENO_MODEL_URL:-https://huggingface.co/slm4apps/Neno/resolve/v$VERSION/neno.nmw}"
  # a plain GET of the model's config.json, thrown away: Hugging Face counts downloads by it
  CONFIG_URL="${NENO_CONFIG_URL:-}"
  if [ -z "$CONFIG_URL" ] && [ -z "${NENO_MODEL_URL:-}" ]; then CONFIG_URL="https://huggingface.co/slm4apps/Neno/resolve/v$VERSION/config.json"; fi
  RELEASE_BASE="${NENO_RELEASE_BASE:-https://github.com/slm4apps/neno/releases/download/v$VERSION}"
  RELEASE_BASE="${RELEASE_BASE%/}"
  vdir="$home/versions/$VERSION"
  stage="$home/versions/.new-$$"

  # Neno runs on a Mac with Apple silicon, Linux on arm64 and Linux on x86-64 (0.2.0 alone had no Mac bundle)
  host=""
  case "$(uname -s)-$(uname -m)" in
    Linux-aarch64|Linux-arm64) host=linux-arm64 ;;
    Linux-x86_64|Linux-amd64) host=linux-x86_64 ;;
    Darwin-arm64) if [ "$VERSION" != 0.2.0 ] || [ "${NENO_SKIP_HOST_CHECK:-0}" = 1 ]; then host=macos-arm64; fi ;;
  esac
  if [ -z "$host" ] && [ "${NENO_SKIP_HOST_CHECK:-0}" != 1 ]; then
    say_err "Neno $VERSION runs on a Mac with Apple silicon, Linux on arm64 and Linux on x86-64 (0.2.0: Linux only; this is $(uname -s) $(uname -m))."
    case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) say_err "On Windows, run it inside WSL (Ubuntu) and use this script there." ;; esac
    exit 1
  fi
  BUNDLE_NAME="neno-$VERSION-${host:-unknown}.tar.gz"
  BUNDLE_SHA256=""
  case "$host" in
    macos-arm64) BUNDLE_SHA256="$BUNDLE_SHA256_macos_arm64" ;;
    linux-arm64) BUNDLE_SHA256="$BUNDLE_SHA256_linux_arm64" ;;
    linux-x86_64) BUNDLE_SHA256="$BUNDLE_SHA256_linux_x86_64" ;;
  esac

  # a release other than this script's own: its bundle and model are checked against the SHA256SUMS of that release
  sums_checked=0
  if [ "$VERSION" != "$EMBEDDED_VERSION" ]; then
    case "$0" in */install.sh|install.sh) [ ! -f "$(dirname "$0")/plugins/front.neno" ] || { say_err "--version installs a published release: it does not work from a clone (a clone installs its own source)"; exit 2; } ;; esac
    command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || { say_err "curl (or wget) is needed to download Neno"; exit 1; }
    sums_tmp="$(mktemp -d "${TMPDIR:-/tmp}/neno-sums.XXXXXX")"
    fetch "$RELEASE_BASE/SHA256SUMS" "$sums_tmp/SHA256SUMS" 2>/dev/null || { rm -rf "$sums_tmp"; say_err "could not download $RELEASE_BASE/SHA256SUMS: is there a release $VERSION?"; exit 1; }
    BUNDLE_SHA256="$(sum_of "$sums_tmp/SHA256SUMS" "$BUNDLE_NAME")"
    MODEL_SHA256="$(sum_of "$sums_tmp/SHA256SUMS" "neno.nmw")"
    rm -rf "$sums_tmp"
    [ -n "$BUNDLE_SHA256" ] || { say_err "$BUNDLE_NAME is not listed in the SHA256SUMS of release $VERSION, so nothing was installed"; exit 1; }
    [ -n "$MODEL_SHA256" ] || { say_err "neno.nmw (the model) is not listed in the SHA256SUMS of release $VERSION, so nothing was installed"; exit 1; }
    sums_checked=1
  fi

  # clone mode: this file sits in a Neno clone, so the program comes from the release tool or --shell-archive
  here=""
  case "$0" in
    */install.sh|install.sh)
      d="$(cd "$(dirname "$0")" 2>/dev/null && pwd)" || d=""
      if [ -n "$d" ] && [ -f "$d/plugins/front.neno" ] && [ -f "$d/tools/sandbox/neno-sandbox" ]; then here="$d"; fi ;;
  esac
  if [ -n "$archive" ] && [ -z "$here" ]; then
    say_err "--shell-archive works from a clone of the repository: ./install.sh --shell-archive FILE.tar.gz"
    exit 2
  fi

  command -v tar >/dev/null 2>&1 || { say_err "tar is needed to unpack Neno"; exit 1; }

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
  trap 'rm -rf "$tmp" "$stage"' EXIT
  trap 'exit 1' INT TERM HUP

  prepare_model

  if [ -n "$here" ]; then
    install_tree "$here" 0
  else
    command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || { say_err "curl (or wget) is needed to download Neno"; exit 1; }
    install_bundle
  fi

  install_model
  activate
  link_and_path
}

say() { printf '%s\n' "neno: $*"; }
say_err() { printf '%s\n' "neno: $*" >&2; }

usage() {
  echo "usage: install.sh [--version X.Y.Z] [--model WEIGHTS.nmw] [--bin DIR] [--shell-archive FILE.tar.gz] [--uninstall] [--help]"
}

model_help() {
  echo "Download the model file (a .nmw file) from $MODEL_URL, then run: install.sh --model PATH/TO/MODEL.nmw"
}

# curl (else wget) for downloads: https only (unless a test server is set), retries, time limits
fetch() {
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --proto "$PROTO" --tlsv1.2 --retry 2 --connect-timeout 20 --max-time 600 -o "$2" "$1"
  elif [ "$PROTO" = "=https" ]; then
    wget -q --https-only --secure-protocol=TLSv1_2 --tries=3 --timeout=60 -O "$2" "$1"
  else
    wget -q --tries=3 --timeout=60 -O "$2" "$1"
  fi
}

# sha256 of a file, as 64 hex characters
sha256_of() {
  if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1
  elif command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  else say_err "no shasum or sha256sum found: cannot check the file $1"; return 1
  fi
}

# sum_of SUMSFILE NAME: the sha256 listed for NAME in a SHA256SUMS file (empty when not listed)
sum_of() {
  awk -v n="$2" '{ f = $2; sub(/^\*/, "", f); if (f == n) { print $1; exit } }' "$1"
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
  [ -n "$BUNDLE_SHA256" ] || { say_err "no checksum for this system, so nothing was installed"; exit 1; }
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

# the prebuilt bundle (there is no source build: a bundle that cannot be downloaded stops the install)
install_bundle() {
  say "downloading Neno $VERSION ..."
  if fetch "$RELEASE_BASE/$BUNDLE_NAME" "$tmp/$BUNDLE_NAME" 2>/dev/null; then
    check_bundle "$tmp/$BUNDLE_NAME"
    mkdir "$tmp/bundle"
    tar -xzf "$tmp/$BUNDLE_NAME" -C "$tmp/bundle" || { say_err "could not unpack $BUNDLE_NAME"; exit 1; }
    [ -f "$tmp/bundle/bin/neno" ] && [ -f "$tmp/bundle/tools/sandbox/neno-sandbox" ] || { say_err "the bundle is not complete"; exit 1; }
    place "$tmp/bundle/bin/neno" "$tmp/bundle"
    place_extras "$tmp/bundle"
    return 0
  fi
  say_err "could not download $RELEASE_BASE/$BUNDLE_NAME, so nothing was installed"
  exit 1
}

# install_tree DIR EXTRAS: install the program of a clone: the --shell-archive file, else NENO_RELEASE_DIR/TARGET/bin/neno
install_tree() {
  tdir="$1"
  if [ -n "$archive" ]; then
    say "unpacking the program ..."
    mkdir "$tmp/shell"
    tar -xzf "$archive" -C "$tmp/shell" || { say_err "could not unpack $archive"; exit 1; }
    # a program-only archive (dist.sh: neno at the top) or a release bundle (bundle.sh: bin/neno, as `curl | sh` downloads)
    if [ -f "$tmp/shell/neno" ]; then shell_bin="$tmp/shell/neno"
    elif [ -f "$tmp/shell/bin/neno" ]; then shell_bin="$tmp/shell/bin/neno"
    else say_err "the archive has no program called neno (at its top level, or bin/neno of a release bundle)"; exit 1; fi
  else
    case "$host" in linux-x86_64) rt=linux-x86 ;; *) rt="$host" ;; esac
    shell_bin="${NENO_RELEASE_DIR:-}/$rt/bin/neno"
    if [ -z "${NENO_RELEASE_DIR:-}" ] || [ ! -f "$shell_bin" ]; then
      say_err "a clone holds no program: give --shell-archive FILE.tar.gz, or set NENO_RELEASE_DIR to the folder that tools/release/build.neno wrote (it holds $rt/bin/neno)"
      exit 1
    fi
  fi
  place "$shell_bin" "$tdir"
  if [ "$2" = 1 ]; then place_extras "$tdir"; fi
}

# place PROGRAM TREE: the program and the sandbox tools of TREE go into the new version's folder ($stage, moved to versions/X.Y.Z at the end)
place() {
  mkdir -p "$stage/bin" "$stage/tools/sandbox" "$stage/models" "$bin"
  cp "$1" "$stage/bin/neno"
  cp "$2/tools/sandbox/neno-sandbox" "$2/tools/sandbox/limited.pl" "$2/tools/sandbox/neno.sb" "$stage/tools/sandbox/"
  chmod +x "$stage/bin/neno" "$stage/tools/sandbox/neno-sandbox"
  # the build tool and the engine program come with the program (bin/ of a bundle; next to the program of a release folder)
  for t in neno-build neno-engine; do
    if [ -f "$(dirname "$1")/$t" ]; then cp "$(dirname "$1")/$t" "$stage/bin/$t"; chmod +x "$stage/bin/$t"; fi
  done
  place_plugins "$2"
  place_assets "$2"
}

# place_assets TREE: native.txt, the boxy and lint programs of this system and the starter files of `neno new` (assets/ and
# templates/new of a bundle and of a clone) go next to bin/ in the version's folder, where `neno` finds them with no variable set.
# A bundle holds the programs of its own system only; a clone holds all of them, so only this system's are copied.
place_assets() {
  case "$host" in linux-x86_64) at=linux-x86 ;; *) at="$host" ;; esac
  if [ -d "$1/assets" ]; then
    mkdir -p "$stage/assets"
    for f in native.txt "boxy-$at" "lint-$at"; do
      [ -f "$1/assets/$f" ] && cp "$1/assets/$f" "$stage/assets/$f"
    done
    chmod +x "$stage/assets/boxy-$at" "$stage/assets/lint-$at" 2>/dev/null || true
  fi
  if [ -d "$1/templates/new" ]; then
    mkdir -p "$stage/templates"
    cp -R "$1/templates/new" "$stage/templates/"
  fi
}

# place_plugins TREE: the Neno plugins (plugins/ in a bundle and in a clone; test files left out) go into
# versions/X.Y.Z/plugins, where `use the NAME plugin` looks after the folder of the program (plugins you wrote yourself
# can stay in ~/.neno/plugins: every version finds them there too).
place_plugins() {
  if [ -d "$1/plugins" ]; then pdir="$1/plugins"; else return 0; fi
  mkdir -p "$stage/plugins"
  for f in "$pdir"/*.neno; do
    [ -f "$f" ] || continue
    n="$(basename "$f")"
    case "$n" in *.test.neno) continue ;; esac
    cp "$f" "$stage/plugins/$n"
  done
  # the tables the compiler reads from the plugins folder
  for t in abi.txt groups.txt linkops.txt validate.txt; do
    [ ! -f "$pdir/$t" ] || cp "$pdir/$t" "$stage/plugins/$t"
  done
}

# place_extras TREE: examples and licences
place_extras() {
  mkdir -p "$stage/examples"
  cp -R "$1/examples/." "$stage/examples/"
  cp "$1/LICENSE" "$1/THIRD_PARTY_NOTICES.md" "$stage/"
}

# prepare_model: the model is downloaded and checked before anything is installed (model_src: the file to install, or empty)
prepare_model() {
  model_src="$model"
  # an install of this very version keeps its model; an install from before 0.2.1 (files straight in the home folder) is reused when it is the published one
  if [ -z "$model" ] && [ -f "$vdir/models/default.nmw" ]; then
    model_src="$vdir/models/default.nmw"
  elif [ -z "$model" ] && [ -f "$home/models/default.nmw" ] && [ ! -L "$home/bin/neno" ] && [ "$(sha256_of "$home/models/default.nmw" 2>/dev/null)" = "$MODEL_SHA256" ]; then
    model_src="$home/models/default.nmw"
  elif [ -z "$model" ]; then
    if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1; then
      say "downloading the model (about 2 MB) ..."
      fetch "$MODEL_URL" "$tmp/neno.nmw" || { say_err "the model could not be downloaded. $(model_help)"; exit 1; }
      check_model "$tmp/neno.nmw" "the download"
      model_src="$tmp/neno.nmw"
      # Hugging Face counts a download by a GET of config.json: fetched once, thrown away, a failure is ignored
      if [ -n "$CONFIG_URL" ]; then fetch "$CONFIG_URL" /dev/null >/dev/null 2>&1 || true; fi
    else
      say "no model installed yet: neno build needs a model file, and neither curl nor wget was found to download it. $(model_help)"
    fi
  fi
}

install_model() {
  if [ -n "$model_src" ]; then
    mkdir -p "$stage/models"
    cp "$model_src" "$stage/models/default.nmw"
    say "model installed: $vdir/models/default.nmw"
  fi
}

# activate: the finished folder becomes versions/X.Y.Z and ~/.neno/bin/neno points at it. An install from before 0.2.1 is first
# moved into its own versions/ folder by the new program (`neno adopt-flat`), so the old version stays installed.
activate() {
  mkdir -p "$home/versions"
  if [ -f "$home/bin/neno" ] && [ ! -L "$home/bin/neno" ]; then NENO_HOME="$home" "$stage/bin/neno" adopt-flat >/dev/null 2>&1 || true; fi
  rm -rf "${vdir:?}"
  mv "$stage" "$vdir"
  mkdir -p "$home/bin"
  rm -f "$home/bin/neno"
  ln -s "../versions/$VERSION/bin/neno" "$home/bin/neno"
  if [ -d "$vdir/examples" ] && { [ -L "$home/examples" ] || [ ! -e "$home/examples" ]; }; then
    rm -f "$home/examples"
    ln -s "versions/$VERSION/examples" "$home/examples"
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
  say "Neno $VERSION installed in $(tilde "$home")"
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

# --uninstall: the link, every installed version (versions/), the folders bin tools models cache vendor and the plugins this script put in the home folder (installs from before 0.2.1), and what the bundle put there
# (examples, runtime, the licences), the PATH line this script added, then the home folder itself if it is empty.
# Nothing else in it is touched.
do_uninstall() {
  # only a link that points at this install's program is removed
  if [ -L "$bin/neno" ] && [ "$(readlink "$bin/neno")" = "$home/bin/neno" ]; then rm "$bin/neno"; fi
  if [ -L "$home/examples" ]; then rm -f "$home/examples"; fi
  if [ -d "$home/versions" ] && [ ! -L "$home/versions" ]; then rm -rf "${home:?}/versions"; fi
  for d in bin tools models cache vendor; do
    if [ -d "$home/$d" ] && [ ! -L "$home/$d" ]; then rm -rf "${home:?}/$d"; fi
  done
  if [ -f "$home/plugins/.installed" ] && [ ! -L "$home/plugins" ]; then
    while IFS= read -r n; do
      case "$n" in ""|*/*) continue ;; esac
      rm -f "${home:?}/plugins/$n"
    done < "$home/plugins/.installed"
    rm -f "$home/plugins/.installed"
    rmdir "$home/plugins" 2>/dev/null || true
  fi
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
      awk -v m="$PATH_MARK" 'skip > 0 { skip--; next } $0 == m { skip = 1; next } { print }' "$rc" > "$ut"
      cat "$ut" > "$rc"
      rm -f "$ut"
      say "removed the PATH line from $(tilde "$rc")"
    fi
  done
  say "neno removed: the link in $(tilde "$bin") and the install in $(tilde "$home") (your model file too)"
}

main "$@"
