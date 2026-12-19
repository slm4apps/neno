#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Neno one-line install for macOS on Apple silicon, Linux on arm64 and Linux on x86-64:
#
#   curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
#
# Needs curl (or wget) and tar, nothing else: no clone, no Rust, no C compiler. What it does, in order (nothing else):
#   1. downloads the prebuilt bundle of your system from the GitHub release and checks its sha256 (BUNDLE_SHA256_* below)
#   2. unpacks it into ~/.neno: bin/ (the neno program), tools/sandbox/, plugins/ (the Neno plugins that `use the NAME plugin`
#      finds: terminal, json, test and the rest), examples/ and the licences
#   3. downloads the model (about 2 MB) from Hugging Face and checks its sha256 (MODEL_SHA256 below); it also fetches the
#      model's config.json once and throws it away (Hugging Face counts downloads by that file)
#   4. links neno into ~/.local/bin and puts that folder on your PATH (one line in ~/.zshrc, ~/.bash_profile or ~/.bashrc)
# It asks nothing and needs no admin rights. Read the script first: open the URL in a browser.
# Windows: run Neno inside WSL (Ubuntu) and use this script there.
#
# Run from a clone (./install.sh) it builds the shell with cargo instead of downloading the bundle.
# When the bundle cannot be downloaded it builds from the source of the release tag, if cargo is installed.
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
#   NENO_SKIP_HOST_CHECK=1 skips the system check, only for developing Neno itself.
# For tests, these point the downloads at another server (every file is still checked against the sha256 below):
#   NENO_RELEASE_BASE  folder that holds neno-VERSION-HOST.tar.gz (HOST: macos-arm64, linux-arm64, linux-x86_64)
#                      (default https://github.com/slm4apps/neno/releases/download/vVERSION)
#   NENO_SOURCE_URL    source tarball of the tag, used when the bundle is unavailable
#   NENO_MODEL_URL     the model file
#   NENO_CONFIG_URL    the model's config.json (with NENO_MODEL_URL set, only fetched when this is set too)
set -eu

main() {
  VERSION="0.2.0"
  # sha256 of neno-VERSION-HOST.tar.gz for each system, written by tools/release/bundle.sh (one run per system)
  BUNDLE_SHA256_macos_arm64="0000000000000000000000000000000000000000000000000000000000000000"
  BUNDLE_SHA256_linux_arm64="a7f5953f7fb174cb6af282296670526da041a6aa6eaa26d4235b108b0bc27ba0"
  BUNDLE_SHA256_linux_x86_64="d27672b0d2278d3290018a2ee14b766c27832d50029a079c1c1c965c1cab6d80"
  # The model file is named by what it is; the version is only in the tag (resolve/v0.2.0).
  MODEL_URL="${NENO_MODEL_URL:-https://huggingface.co/slm4apps/Neno/resolve/v0.2.0/neno.nmw}"
  MODEL_SHA256="40cee7c48a3a9791e91711c0619c61fb712cc3487be1c026251cdb0f6705e2d9"
  # a plain GET of the model's config.json, thrown away: Hugging Face counts downloads by it
  CONFIG_URL="${NENO_CONFIG_URL:-}"
  if [ -z "$CONFIG_URL" ] && [ -z "${NENO_MODEL_URL:-}" ]; then CONFIG_URL="https://huggingface.co/slm4apps/Neno/resolve/v0.2.0/config.json"; fi
  RELEASE_BASE="${NENO_RELEASE_BASE:-https://github.com/slm4apps/neno/releases/download/v$VERSION}"
  SOURCE_URL="${NENO_SOURCE_URL:-https://github.com/slm4apps/neno/archive/refs/tags/v$VERSION.tar.gz}"
  PATH_MARK="# added by the Neno installer"

  # downloads are https only, unless a test server is named above
  PROTO="=https"
  if [ -n "${NENO_RELEASE_BASE:-}${NENO_SOURCE_URL:-}${NENO_MODEL_URL:-}${NENO_CONFIG_URL:-}" ]; then PROTO="=https,http"; fi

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

  # Neno $VERSION runs on Linux on arm64 and Linux on x86-64 (the Mac runtime layer comes in 0.2.1).
  host=""
  case "$(uname -s)-$(uname -m)" in
    Linux-aarch64|Linux-arm64) host=linux-arm64 ;;
    Linux-x86_64|Linux-amd64) host=linux-x86_64 ;;
  esac
  if [ -z "$host" ] && [ "${NENO_SKIP_HOST_CHECK:-0}" != 1 ]; then
    say_err "Neno $VERSION runs on Linux on arm64 and Linux on x86-64 (this is $(uname -s) $(uname -m))."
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
  trap 'rm -rf "$tmp"' EXIT
  trap 'exit 1' INT TERM HUP

  prepare_model

  if [ -n "$here" ]; then
    command -v cargo >/dev/null 2>&1 || { say_err "cargo not found: install Rust from https://rustup.rs and run again"; exit 1; }
    install_tree "$here" 0
  else
    command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || { say_err "curl (or wget) is needed to download Neno"; exit 1; }
    install_bundle
  fi

  install_model
  link_and_path
}

say() { printf '%s\n' "neno: $*"; }
say_err() { printf '%s\n' "neno: $*" >&2; }

usage() {
  echo "usage: install.sh [--model WEIGHTS.nmw] [--bin DIR] [--shell-archive FILE.tar.gz] [--uninstall] [--help]"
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
    return 0
  fi
  say "the prebuilt bundle is not available, trying the source of v$VERSION"
  command -v cargo >/dev/null 2>&1 || { say_err "could not download $RELEASE_BASE/$BUNDLE_NAME, and cargo is not installed to build from source: install Rust from https://rustup.rs and run again"; exit 1; }
  fetch "$SOURCE_URL" "$tmp/source.tar.gz" || { say_err "could not download the source from $SOURCE_URL"; exit 1; }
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
  place_plugins "$2"
}

# place_plugins TREE: the Neno plugins (plugins/ in a bundle, plugins02/ in a clone; test files left out) go into
# $home/plugins, where `use the NAME plugin` looks after the folder of the program. The file .installed lists what was
# put there, so --uninstall removes only those files and not plugins you wrote yourself.
place_plugins() {
  if [ -d "$1/plugins" ]; then pdir="$1/plugins"; elif [ -d "$1/plugins02" ]; then pdir="$1/plugins02"; else return 0; fi
  mkdir -p "$home/plugins"
  : > "$home/plugins/.installed"
  for f in "$pdir"/*.neno; do
    [ -f "$f" ] || continue
    n="$(basename "$f")"
    case "$n" in *.test.neno) continue ;; esac
    cp "$f" "$home/plugins/$n"
    printf '%s\n' "$n" >> "$home/plugins/.installed"
  done
}

# place_extras TREE: examples and licences (a file in the home folder marks them as put there by this script)
place_extras() {
  mkdir -p "$home/examples"
  cp -R "$1/examples/." "$home/examples/"
  cp "$1/LICENSE" "$1/THIRD_PARTY_NOTICES.md" "$home/"
  : > "$home/.bundle"
}

# prepare_model: the model is downloaded and checked before anything is installed (model_src: the file to install, or empty)
prepare_model() {
  model_src="$model"
  if [ -z "$model" ] && [ ! -f "$home/models/default.nmw" ]; then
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

# --uninstall: the link, the folders bin tools models cache vendor and the plugins this script put in the home folder, and what the bundle put there
# (examples, runtime, the licences), the PATH line this script added, then the home folder itself if it is empty.
# Nothing else in it is touched.
do_uninstall() {
  # only a link that points at this install's program is removed
  if [ -L "$bin/neno" ] && [ "$(readlink "$bin/neno")" = "$home/bin/neno" ]; then rm "$bin/neno"; fi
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
