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
export NENO_NO_MODIFY_PATH=1 NENO_UPDATE_CHECK=off
[ "$(uname -s)" = Linux ] || export NENO_SKIP_HOST_CHECK=1
MSHA=$(shasum -a 256 "$MODEL" 2>/dev/null | cut -d' ' -f1); [ -n "$MSHA" ] || MSHA=$(sha256sum "$MODEL" | cut -d' ' -f1)

# ---- two releases built from this repository: the second one only differs in its version number ----
mkdir -p "$T/dist" "$T/home" "$T/linkbin"
for v in 0.2.0 0.2.1; do
  d="$T/tree-$v"; mkdir -p "$d/tools/release"
  ( cd "$REPO" && tar -cf - neno.neno tools/sandbox plugins examples assets templates LICENSE THIRD_PARTY_NOTICES.md install.sh ) | tar -xf - -C "$d"
  cp "$REPO/tools/release/bundle.sh" "$d/tools/release/"
  # the programs of this release: neno is built from the tree with this version number (it is written in plugins/front.neno); the build tool and the engine are the release folder's own
  sed -i.bak "s/neno 0\\.2\\.2\\\\nedition/neno $v\\\\nedition/" "$d/plugins/front.neno"
  sed -i.bak "s/^  give back \"0\\.2\\.2\"\$/  give back \"$v\"/" "$d/plugins/versions.neno"; rm -f "$d"/plugins/*.bak   # versions.mine: the version the lock pins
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
TO=""; command -v timeout >/dev/null 2>&1 && TO="timeout 300"   # a Mac has no timeout command
inst() { HOME="$T/home" $TO sh "$@"; }

# ---- 1. fresh install of 0.2.0 ----
NENO_HOME="$NH" inst "$T/pub-0.2.0/install.sh" --bin "$LB" >"$T/i1.log" 2>&1
check fresh-install-exit "$?" 0
check fresh-version-dir "$([ -x "$NH/versions/0.2.0/bin/neno" ] && echo yes)" yes
check fresh-model-in-version "$([ -f "$NH/versions/0.2.0/models/default.nmw" ] && echo yes)" yes
check fresh-sandbox-in-version "$([ -x "$NH/versions/0.2.0/tools/sandbox/neno-sandbox" ] && echo yes)" yes
check fresh-active-link "$(readlink "$N")" "../versions/0.2.0/bin/neno"
check fresh-examples-link "$([ -f "$NH/examples/hello.neno" ] && echo yes)" yes
check fresh-path-link "$(readlink "$LB/neno")" "$NH/bin/neno"
export NENO_HOME="$NH"
check fresh-runs "$("$LB/neno" --version | head -1)" "neno 0.2.0"
check fresh-no-leftovers "$(ls -A "$NH/versions" | tr '\n' ' ')" "0.2.0 "
"$N" versions >"$T/v1.log" 2>&1
check versions-exit "$?" 0
check versions-installed "$(grep -c '0.2.0  (active)' "$T/v1.log")" 1
check versions-available "$(sed -n '/^available:/,$p' "$T/v1.log" | tr -s ' \n' ' ')" "available: 0.2.0 (installed) 0.2.1 "

# ---- 2. a project built with 0.2.0 is pinned to it ----
P="$T/proj"; mkdir -p "$P"; cp "$REPO/examples/hello.neno" "$P/app.neno"
(cd "$P" && "$N" build app.neno -o app0 $BT >"$T/b0.log" 2>&1)
check build0-exit "$?" 0
check pin-written "$(head -1 "$P/app.neno.lock")" "neno 0.2.0 model $MSHA"
check pin-said "$(has "$T/b0.log" 'pinned to Neno 0.2.0')" yes
(cd "$P" && "$N" build app.neno -o app0b $BT >"$T/b0b.log" 2>&1)
check pin-same-quiet "$(has "$T/b0b.log" 'pin')" no
check pin-one-line "$(grep -c '^neno ' "$P/app.neno.lock")" 1

# ---- 3. neno update: 0.2.0 -> 0.2.1 beside it ----
"$N" update >"$T/u1.log" 2>&1
check update-exit "$?" 0
check update-installed "$([ -x "$NH/versions/0.2.1/bin/neno" ] && [ -x "$NH/versions/0.2.0/bin/neno" ] && echo yes)" yes
check update-active "$("$N" --version | head -1)" "neno 0.2.1"
check update-link "$(readlink "$N")" "../versions/0.2.1/bin/neno"
check update-checked "$(has "$T/u1.log" 'bundle checked: sha256 matches SHA256SUMS')" yes
check update-model-copied "$(has "$T/u1.log" 'the same file as an installed version')" yes
check update-changed-from "$(has "$T/u1.log" 'Changed from 0.2.0')" yes
check update-changed-from-end "$(has "$T/u1.log" 'old\.')" no
"$N" update >"$T/u1b.log" 2>&1
check update-latest-exit "$?" 0
check update-latest-text "$(has "$T/u1b.log" 'is the latest release')" yes
check update-no-leftovers "$(ls -A "$NH" | grep -c '^\.install')" 0

# ---- 4. the pinned project builds with 0.2.0 after the update: same bytes ----
(cd "$P" && "$N" build app.neno -o app1 $BT >"$T/b1.log" 2>&1)
check pinned-build-exit "$?" 0
check pinned-build-said "$(has "$T/b1.log" 'pinned to Neno 0.2.0: building with it')" yes
cmp -s "$P/app0" "$P/app1"; check pinned-bytes-identical "$?" 0
check pin-kept "$(head -1 "$P/app.neno.lock")" "neno 0.2.0 model $MSHA"
# an unpinned project builds with the active version and is pinned to it
cp "$P/app.neno" "$P/fresh.neno"
(cd "$P" && "$N" build fresh.neno -o fresh $BT >"$T/b2.log" 2>&1)
check unpinned-build "$(head -1 "$P/fresh.neno.lock" | cut -d' ' -f1-2)" "neno 0.2.1"
# a model other than the pinned one is a mismatch (same version)
printf 'not the pinned model' > "$T/other.nmw"
(cd "$P" && "$N" build fresh.neno -o x $BT --model "$T/other.nmw" >"$T/b3.log" 2>&1)
check model-mismatch-exit "$?" 2
check model-mismatch-text "$(has "$T/b3.log" 'pinned to model')" yes

# ---- 5. use, remove ----
"$N" use 0.2.0 >"$T/use.log" 2>&1
check use-exit "$?" 0
check use-active "$("$N" --version | head -1)" "neno 0.2.0"
"$N" use 0.2.1 >/dev/null 2>&1
"$N" use 9.9.9 >"$T/use2.log" 2>&1
check use-missing-exit "$?" 2
check use-missing-text "$(has "$T/use2.log" 'is not installed')" yes
"$N" use ../x >"$T/use3.log" 2>&1
check use-bad-version-exit "$?" 2
check use-bad-version-text "$(has "$T/use3.log" 'is not a version')" yes
"$N" remove 0.2.1 >"$T/rm1.log" 2>&1
check remove-active-exit "$?" 2
check remove-active-kept "$([ -d "$NH/versions/0.2.1" ] && echo yes)" yes
"$N" remove 0.2.0 >"$T/rm2.log" 2>&1
check remove-exit "$?" 0
check remove-gone "$([ -d "$NH/versions/0.2.0" ] && echo yes || echo no)" no
"$N" remove 0.2.0 >/dev/null 2>&1
check remove-twice-exit "$?" 2

# ---- 6. the pinned version is gone: the plan's message; update --to brings it back; --repin moves the pin ----
(cd "$P" && "$N" build app.neno -o app2 $BT >"$T/b4.log" 2>&1)
check unpinned-missing-exit "$?" 2
check unpinned-missing-text "$(grep -c 'this project is pinned to Neno 0.2.0: run `neno update --to 0.2.0` to install it, or `neno build app.neno --repin` to move the pin to 0.2.1' "$T/b4.log")" 1
check unpinned-missing-no-output "$([ -e "$P/app2" ] && echo yes || echo no)" no
"$N" update --to 0.2.0 >"$T/u2.log" 2>&1
check update-to-exit "$?" 0
check update-to-active "$("$N" --version | head -1)" "neno 0.2.0"
"$N" use 0.2.1 >/dev/null 2>&1
(cd "$P" && "$N" build app.neno -o app3 $BT >"$T/b5.log" 2>&1)
cmp -s "$P/app0" "$P/app3"; check pinned-again-identical "$?" 0
(cd "$P" && "$N" build app.neno -o app4 $BT --repin >"$T/b6.log" 2>&1)
check repin-exit "$?" 0
check repin-pin "$(head -1 "$P/app.neno.lock")" "neno 0.2.1 model $MSHA"
check repin-said "$(has "$T/b6.log" 'pin moved from Neno 0.2.0 to Neno 0.2.1')" yes
check repin-one-line "$(grep -c '^neno ' "$P/app.neno.lock")" 1
(cd "$P" && "$N" build app.neno -o app5 $BT >"$T/b7.log" 2>&1)
check after-repin-no-switch "$(has "$T/b7.log" 'building with it')" no

# ---- 7. a download that does not match SHA256SUMS installs nothing ----
host=$(ls "$T/dist" | sed -n 's/^neno-0.2.1-\(.*\)\.tar\.gz$/\1/p' | head -1)
cp "$T/dist/neno-0.2.1-$host.tar.gz" "$T/dist/neno-0.2.2-$host.tar.gz"
printf '%s  neno-0.2.2-%s.tar.gz\n%s  neno.nmw\n' "$(printf 'a%.0s' $(seq 64))" "$host" "$MSHA" >> "$T/dist/SHA256SUMS"
"$N" update --to 0.2.2 >"$T/u3.log" 2>&1
check badsum-exit "$?" 2
check badsum-text "$(has "$T/u3.log" 'does not match SHA256SUMS, so nothing was installed')" yes
check badsum-nothing "$([ -e "$NH/versions/0.2.2" ] && echo yes || echo no)" no
"$N" update --to 0.2.7 >"$T/u4.log" 2>&1
check unknown-release-exit "$?" 2
check unknown-release-nothing "$(ls -A "$NH/versions" | tr '\n' ' ')" "0.2.0 0.2.1 "
"$N" update --to >/dev/null 2>&1; check update-usage-exit "$?" 2

# ---- 8. the update notice ----
"$N" use 0.2.0 >/dev/null 2>&1
rm -f "$NH/cache/update-check"
unset NENO_UPDATE_CHECK
(cd "$P" && "$N" build fresh.neno -o f1 $BT >"$T/n0.out" 2>"$T/n0.err")
check notice-first-build-quiet "$(has "$T/n0.err" 'is available')" no
for i in $(seq 1 40); do grep -q '^latest' "$NH/cache/update-check" 2>/dev/null && break; sleep 0.25; done
check notice-check-in-background "$(grep '^latest' "$NH/cache/update-check")" "latest 0.2.1"
(cd "$P" && "$N" build fresh.neno -o f2 $BT >"$T/n1.out" 2>"$T/n1.err")
check notice-line "$(grep -c 'Neno 0.2.1 is available (this is 0.2.0): run `neno update`' "$T/n1.err")" 1
check notice-one-line "$(grep -c 'neno:' "$T/n1.err")" 1
(cd "$P" && "$N" build fresh.neno -o f3 $BT >"$T/n2.out" 2>"$T/n2.err")
check notice-once-a-day "$(has "$T/n2.err" 'is available')" no
# off: no line, and the stamp is left alone
sed -i.bak 's/^noticed .*/noticed 0/' "$NH/cache/update-check"; rm -f "$NH/cache/update-check.bak"
cp "$NH/cache/update-check" "$T/stamp.before"
# the old name NENO_NO_UPDATE_CHECK was removed in 0.2.2: it stops with a note that names the new setting
(cd "$P" && NENO_NO_UPDATE_CHECK=1 "$N" build fresh.neno -o f4 $BT >"$T/n3.out" 2>"$T/n3.err")
check notice-old-name-exit "$?" 2
check notice-old-name-text "$(has "$T/n3.err" 'NENO_NO_UPDATE_CHECK was removed in 0.2.2: set NENO_UPDATE_CHECK=off instead')" yes
cmp -s "$NH/cache/update-check" "$T/stamp.before"; check notice-off-untouched "$?" 0
(cd "$P" && NENO_UPDATE_CHECK=off "$N" build fresh.neno -o f4 $BT >"$T/n3b.out" 2>"$T/n3b.err")
check notice-switch-off-quiet "$(has "$T/n3b.err" 'is available')" no
cmp -s "$NH/cache/update-check" "$T/stamp.before"; check notice-switch-off-untouched "$?" 0
(cd "$P" && NENO_UPDATE_CHECK=maybe "$N" build fresh.neno -o f4 $BT >"$T/n3c.out" 2>"$T/n3c.err")
check notice-switch-unknown-exit "$?" 2
check notice-switch-unknown-text "$(has "$T/n3c.err" 'NENO_UPDATE_CHECK=maybe is not a value it takes: set it to off')" yes
# offline: nothing printed, the build still passes, and fast
rm -f "$NH/cache/update-check"
t0=$(date +%s)
(cd "$P" && NENO_RELEASE_BASE="http://127.0.0.1:1" "$N" build fresh.neno -o f5 $BT >"$T/n4.out" 2>"$T/n4.err")
check notice-offline-build-exit "$?" 0
check notice-offline-quiet "$(cat "$T/n4.err")" ""
check notice-offline-fast "$([ $(( $(date +%s) - t0 )) -lt 10 ] && echo yes)" yes
NENO_RELEASE_BASE="http://127.0.0.1:1" "$N" update-check; check update-check-offline-exit "$?" 0
export NENO_UPDATE_CHECK=off
"$N" use 0.2.1 >/dev/null 2>&1

# ---- 9. install.sh --version (and NENO_VERSION): a release other than the script's own, checked against SHA256SUMS ----
NH2="$T/nh2"
NENO_HOME="$NH2" inst "$T/pub-0.2.0/install.sh" --version 0.2.1 --bin "$LB" >"$T/i2.log" 2>&1
check iv-exit "$?" 0
check iv-version "$(NENO_HOME="$NH2" "$NH2/bin/neno" --version | head -1)" "neno 0.2.1"
check iv-only-that-version "$(ls "$NH2/versions")" "0.2.1"
check iv-model "$([ -f "$NH2/versions/0.2.1/models/default.nmw" ] && echo yes)" yes
NENO_HOME="$NH2" inst "$T/pub-0.2.0/install.sh" --uninstall --bin "$LB" >"$T/un2.log" 2>&1
check iv-uninstall-exit "$?" 0
check iv-uninstall-gone "$([ -e "$NH2" ] && echo yes || echo no)" no
check iv-uninstall-link "$([ -e "$LB/neno" ] || [ -L "$LB/neno" ] && echo yes || echo no)" no
NENO_VERSION=0.2.1 NENO_HOME="$NH2" inst "$T/pub-0.2.0/install.sh" --bin "$LB" >"$T/i3.log" 2>&1
check iv-env-exit "$?" 0
check iv-env-version "$(NENO_HOME="$NH2" "$NH2/bin/neno" --version | head -1)" "neno 0.2.1"
NENO_HOME="$NH2" inst "$T/pub-0.2.0/install.sh" --uninstall --bin "$LB" >/dev/null 2>&1
NENO_HOME="$NH2" inst "$T/pub-0.2.0/install.sh" --version 0.2 --bin "$LB" >"$T/i4.log" 2>&1
check iv-bad-version-exit "$?" 2
NENO_HOME="$NH2" inst "$T/pub-0.2.0/install.sh" --version 0.9.9 --bin "$LB" >"$T/i5.log" 2>&1
check iv-unknown-release-exit "$?" 1
check iv-unknown-release-nothing "$([ -e "$NH2/versions" ] && echo yes || echo no)" no
NENO_HOME="$NH2" inst "$T/pub-0.2.0/install.sh" --version 0.2.2 --bin "$LB" >"$T/i6.log" 2>&1
check iv-bad-sum-exit "$?" 1
check iv-bad-sum-text "$(has "$T/i6.log" 'does not match the published checksum')" yes

# ---- 10. an install from before 0.2.1 (files straight in the home folder) is kept as a version ----
mk_flat() { # HOME_DIR: what install.sh of 0.2.0 made before side by side versions
  mkdir -p "$1/models"; tar -xzf "$T/dist/neno-0.2.0-$host.tar.gz" -C "$1"; cp "$MODEL" "$1/models/default.nmw"
  : > "$1/.bundle"; ls "$1/plugins" > "$1/plugins/.installed"; }
NH3="$T/nh3"; mk_flat "$NH3"
check flat-is-a-file "$([ -f "$NH3/bin/neno" ] && [ ! -L "$NH3/bin/neno" ] && echo yes)" yes
NENO_HOME="$NH3" "$NH3/bin/neno" update >"$T/f1.log" 2>&1
check flat-update-exit "$?" 0
check flat-kept "$([ -x "$NH3/versions/0.2.0/bin/neno" ] && [ -f "$NH3/versions/0.2.0/models/default.nmw" ] && [ -d "$NH3/versions/0.2.0/tools/sandbox" ] && echo yes)" yes
check flat-new "$(NENO_HOME="$NH3" "$NH3/bin/neno" --version | head -1)" "neno 0.2.1"
check flat-old-runs "$(NENO_HOME="$NH3" "$NH3/versions/0.2.0/bin/neno" --version | head -1)" "neno 0.2.0"
NH4="$T/nh4"; mk_flat "$NH4"
NENO_HOME="$NH4" inst "$T/pub-0.2.1/install.sh" --bin "$LB" >"$T/f2.log" 2>&1
check flat-install-exit "$?" 0
check flat-install-both "$(ls "$NH4/versions" | tr '\n' ' ')" "0.2.0 0.2.1 "
check flat-install-active "$(NENO_HOME="$NH4" "$NH4/bin/neno" --version | head -1)" "neno 0.2.1"
check flat-install-old-kept "$(NENO_HOME="$NH4" "$NH4/versions/0.2.0/bin/neno" --version | head -1)" "neno 0.2.0"
# uninstall removes every version
NENO_HOME="$NH4" inst "$T/pub-0.2.1/install.sh" --uninstall --bin "$LB" >/dev/null 2>&1
check uninstall-all "$([ -e "$NH4" ] && echo yes || echo no)" no

echo "neno.updates.done"
exit $BAD
