#!/bin/bash
# Tests of the version commands: install side by side, `neno update`, `neno versions`, `neno use`, `neno remove`, the project pin
# (`neno build --repin`), the update notice and `install.sh --version`. No network: two fake releases (0.2.0 and 0.2.1) are built
# from this repository into a temporary release folder, and a local `python3 -m http.server` serves it (NENO_RELEASE_BASE).
# Needs: MODEL (a .nmw file), REPO (the repository root), NENO (a neno program built by Neno), NENO_RELEASE_DIR (its folder of tools/release/build.neno: it holds the build tool and the engine), curl, python3, tar. Linux; on a Mac set NENO_SKIP_HOST_CHECK=1 for the installer.
# Everything lives in one temporary folder (the installs, the links, the HOME the installer sees); it is removed at the end.
# Every check prints `ok NAME` or `bad NAME`; the script ends with `neno.updates.done`; the exit code is the number of bad checks.
MODEL=${MODEL:?set MODEL}; REPO=${REPO:?set REPO}; NENO=${NENO:?set NENO}; NENO_RELEASE_DIR=${NENO_RELEASE_DIR:?set NENO_RELEASE_DIR}
export NENO_RELEASE_DIR
case "$(uname -s)-$(uname -m)" in Darwin-arm64) RT=macos-arm64 ;; Linux-aarch64|Linux-arm64) RT=linux-arm64 ;; *) RT=linux-x86 ;; esac
T=$(mktemp -d "${TMPDIR:-/tmp}/neno-upd.XXXXXX"); BAD=0; SRV=""
cleanup() { [ -n "${NENO_TEST_SHOW_LOGS:-}" ] && for f in "$T"/*.log; do echo "--- $f"; cat "$f"; done
  [ -n "$SRV" ] && kill "$SRV" 2>/dev/null; wait 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
check() { # NAME GOT WANT
  if [ "$2" == "$3" ]; then echo "ok $1"; else echo "bad $1"; echo "  got $2"; echo "  want $3"; BAD=$((BAD+1)); fi; }
has() { grep -q -- "$2" "$1" && echo yes || echo no; }
unset NENO_HOME NENO_MODEL NENO_PLUGINS NENO_RELEASE_BASE NENO_MODEL_URL NENO_VERSION
export NENO_NO_MODIFY_PATH=1 NENO_NO_UPDATE_CHECK=1
[ "$(uname -s)" = Linux ] || export NENO_SKIP_HOST_CHECK=1
MSHA=$(shasum -a 256 "$MODEL" 2>/dev/null | cut -d' ' -f1); [ -n "$MSHA" ] || MSHA=$(sha256sum "$MODEL" | cut -d' ' -f1)

# ---- two releases built from this repository: the second one only differs in its version number ----
mkdir -p "$T/dist" "$T/home" "$T/linkbin"
for v in 0.2.0 0.2.1; do
  d="$T/tree-$v"; mkdir -p "$d/tools/release"
  ( cd "$REPO" && tar -cf - neno.neno tools/sandbox plugins examples assets LICENSE THIRD_PARTY_NOTICES.md install.sh ) | tar -xf - -C "$d"
  cp "$REPO/tools/release/bundle.sh" "$d/tools/release/"
  # the programs of this release: neno is built from the tree with this version number (it is written in plugins/front.neno); the build tool and the engine are the release folder's own
  sed -i.bak "s/neno 0\\.2\\.1\\\\nedition/neno $v\\\\nedition/" "$d/plugins/front.neno"; rm -f "$d"/plugins/*.bak
  mkdir -p "$d/rel/$RT/bin"
  cp "$NENO_RELEASE_DIR/$RT/bin/neno-build" "$NENO_RELEASE_DIR/$RT/bin/neno-engine" "$d/rel/$RT/bin/"
  "$NENO" build "$d/neno.neno" --model "$MODEL" --plugins "$d/plugins" --target "$RT" --yes -o "$d/rel/$RT/bin/neno" >"$T/neno-$v.log" 2>&1
  check "program-$v-built" "$?" 0
  NENO_RELEASE_DIR="$d/rel" NENO_DIST_DIR="$T/dist" NENO_MODEL_FILE="$MODEL" bash "$d/tools/release/bundle.sh" "$v" >"$T/bundle-$v.log" 2>&1
  check "release-$v-built" "$?" 0
  sed -i.bak "s/^  MODEL_SHA256=.*/  MODEL_SHA256=\"$MSHA\"/; s/^  EMBEDDED_VERSION=.*/  EMBEDDED_VERSION=\"$v\"/" "$d/install.sh"
  mkdir -p "$T/pub-$v"; cp "$d/install.sh" "$T/pub-$v/install.sh"   # the public file alone, as `curl | sh` runs it (a tree with plugins/front.neno would be a clone)
done
cp "$MODEL" "$T/dist/neno.nmw"
for t in v0.2.1 v0.2.0 v0.2.2-rc1; do printf '<entry><link rel="alternate" type="text/html" href="https://github.com/slm4apps/neno/releases/tag/%s"/></entry>\n' $t; done > "$T/dist/releases.atom"
cat > "$T/dist/changelog-0.2.1.md" <<'EOT'
# Changelog

## 0.2.1, updates

Text that is not printed.

Changed from 0.2.0 (everything else works as before):

- `neno update` and side by side versions.

## 0.2.0, first

Changed from 0.1.1:

- old.
EOT
PORT=$(python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')
python3 -m http.server "$PORT" --bind 127.0.0.1 -d "$T/dist" >"$T/server.log" 2>&1 &
SRV=$!
export NENO_RELEASE_BASE="http://127.0.0.1:$PORT" NENO_MODEL_URL="http://127.0.0.1:$PORT/neno.nmw"
for i in $(seq 1 50); do curl -s -o /dev/null -m 1 "$NENO_RELEASE_BASE/releases.atom" && break; sleep 0.2; done

BT=""; [ "$(uname -s)" = Linux ] || BT="--target linux-arm64"   # a Mac builds Linux programs (the Mac target lacks system call 113)
NH="$T/nh"; LB="$T/linkbin"; N="$NH/bin/neno"
export NENO_HOME="$NH"   # by hand: Luna set it for the installer only, so every later `neno` call used the real ~/.neno of whoever runs the test (and failed where that has no 0.2.0)
TO=""; command -v timeout >/dev/null 2>&1 && TO="timeout 300"   # a Mac has no timeout command
inst() { HOME="$T/home" $TO sh "$@"; }

# ---- below: written by Luna (router tier weak) from docs/reference.md and docs/support.md only, except the marked notice part ----
NENO_HOME="$NH" inst "$T/pub-0.2.0/install.sh" --version 0.2.0 --bin "$LB" >"$T/install-0.2.0.log" 2>&1
check "install-0.2.0-status" "$?" 0
check "install-0.2.0-directory" "$([ -d "$NH/versions/0.2.0" ] && echo yes || echo no)" yes
check "install-0.2.0-active" "$("$N" --version 2>&1 | has /dev/stdin 'neno 0.2.0')" yes

"$N" versions >"$T/versions-initial.log" 2>&1
check "versions-initial-status" "$?" 0
check "versions-initial-installed" "$(has "$T/versions-initial.log" '0.2.0')" yes

P="$T/project"
mkdir -p "$P"
cp "$REPO/examples/hello.neno" "$P/hello.neno"
"$N" build "$P/hello.neno" -o "$P/app" --yes --jobs 1 $BT >"$T/build-first.log" 2>&1
check "pin-first-build-status" "$?" 0
check "pin-first-build-line" "$(head -n 1 "$P/hello.neno.lock" 2>/dev/null)" "neno 0.2.0 model $MSHA"
cp "$P/app" "$P/app-0.2.0"

# ---- notice checks: redone by the mid tier (Luna's two failed: env var passed as an argument; notice expected on the first build). The last check's expected text was narrowed by hand: the real line has backticks around neno update, which the docs' code span cannot show ----
NENO_NO_UPDATE_CHECK=1 "$N" build "$P/hello.neno" -o "$P/app" --yes --jobs 1 $BT >"$T/build-nocheck.log" 2>&1
check "nocheck-status" "$?" 0
check "nocheck-no-notice" "$(has "$T/build-nocheck.log" 'is available')" no

unset NENO_NO_UPDATE_CHECK   # by hand: the harness exports NENO_NO_UPDATE_CHECK=1 for the whole run
"$N" build "$P/hello.neno" -o "$P/app" --yes --jobs 1 $BT >"$T/build-check1.log" 2>&1

check "notice-first-status" "$?" 0
i=0; while [ $i -lt 3 ]; do
  sleep 6
  "$N" build "$P/hello.neno" -o "$P/app" --yes --jobs 1 $BT >"$T/build-check2.log" 2>&1
  check "notice-later-status-$i" "$?" 0
  if [ "$(has "$T/build-check2.log" 'is available')" = yes ]; then break; fi
  i=$((i+1))
done
check "notice-appears" "$(has "$T/build-check2.log" 'is available')" yes
check "notice-names-newer" "$(has "$T/build-check2.log" 'neno: Neno 0.2.1 is available (this is 0.2.0)')" yes

# ---- back to Luna ----

"$N" update --to 0.2.1 >"$T/update-0.2.1.log" 2>&1
check "update-to-0.2.1-status" "$?" 0
check "update-to-0.2.1-installed-beside-0.2.0" "$([ -d "$NH/versions/0.2.0" ] && [ -d "$NH/versions/0.2.1" ] && echo yes || echo no)" yes
check "update-to-0.2.1-active" "$("$N" --version 2>&1 | has /dev/stdin 'neno 0.2.1')" yes

"$N" build "$P/hello.neno" -o "$P/app" --yes --jobs 1 $BT >"$T/build-pinned-0.2.0.log" 2>&1
check "pinned-build-status" "$?" 0
check "pinned-build-says-0.2.0" "$(has "$T/build-pinned-0.2.0.log" '0.2.0')" yes
cmp -s "$P/app-0.2.0" "$P/app"
check "pinned-build-same-bytes" "$?" 0

"$N" use 0.2.0 >"$T/use-0.2.0.log" 2>&1
check "use-0.2.0-status" "$?" 0
check "use-0.2.0-active" "$("$N" --version 2>&1 | has /dev/stdin 'neno 0.2.0')" yes
"$N" use 0.2.1 >"$T/use-0.2.1.log" 2>&1
check "use-0.2.1-status" "$?" 0
check "use-0.2.1-active" "$("$N" --version 2>&1 | has /dev/stdin 'neno 0.2.1')" yes
"$N" remove 0.2.0 >"$T/remove-0.2.0.log" 2>&1
check "remove-0.2.0-status" "$?" 0
check "remove-0.2.0-directory" "$([ -d "$NH/versions/0.2.0" ] && echo yes || echo no)" no

"$N" build "$P/hello.neno" -o "$P/missing-version-app" --yes --jobs 1 $BT >"$T/build-missing-pin.log" 2>&1
check "missing-pinned-version-status" "$?" 2
check "missing-pinned-version-message" "$(has "$T/build-missing-pin.log" 'this project is pinned to Neno 0.2.0')" yes

"$N" update --to 0.2.0 >"$T/update-back-0.2.0.log" 2>&1
check "update-back-to-0.2.0-status" "$?" 0
check "update-back-to-0.2.0-installed" "$([ -d "$NH/versions/0.2.0" ] && echo yes || echo no)" yes
"$N" use 0.2.1 >"$T/use-0.2.1-again.log" 2>&1
check "use-0.2.1-before-repin-status" "$?" 0
"$N" build "$P/hello.neno" -o "$P/repinned-app" --yes --repin --jobs 1 $BT >"$T/build-repin.log" 2>&1
check "repin-build-status" "$?" 0
check "repin-lock-line" "$(head -n 1 "$P/hello.neno.lock" 2>/dev/null)" "neno 0.2.1 model $MSHA"

"$N" remove 0.2.0 >"$T/remove-0.2.0-for-checksum.log" 2>&1
check "remove-0.2.0-for-checksum-status" "$?" 0
cp "$T/dist/SHA256SUMS" "$T/SHA256SUMS.saved"
awk '{print "0000000000000000000000000000000000000000000000000000000000000000  " $2}' "$T/SHA256SUMS.saved" >"$T/dist/SHA256SUMS"
"$N" update --to 0.2.0 >"$T/update-bad-checksum.log" 2>&1
check "bad-checksum-update-status" "$?" 2
check "bad-checksum-installs-nothing" "$([ -d "$NH/versions/0.2.0" ] && echo yes || echo no)" no
mv "$T/SHA256SUMS.saved" "$T/dist/SHA256SUMS"

NENO_HOME="$T/nh-install-version" inst "$T/pub-0.2.0/install.sh" --version 0.2.1 --bin "$T/bin-install-version" >"$T/install-version.log" 2>&1
check "install-sh-version-status" "$?" 0
check "install-sh-version-directory" "$([ -d "$T/nh-install-version/versions/0.2.1" ] && echo yes || echo no)" yes

NENO_HOME="$T/nh-env-version" NENO_VERSION=0.2.1 inst "$T/pub-0.2.0/install.sh" --bin "$T/bin-env-version" >"$T/install-env-version.log" 2>&1
check "install-sh-neno-version-status" "$?" 0
check "install-sh-neno-version-directory" "$([ -d "$T/nh-env-version/versions/0.2.1" ] && echo yes || echo no)" yes

echo neno.updates.done
exit "$BAD"