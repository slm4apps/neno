#!/bin/bash
# The sandbox switch and the sandbox error messages, seen from outside (release 0.2.2):
#   --direct for neno run, neno dev and neno test; NENO_SANDBOX=off for every run; the line that says the sandbox is off;
#   the message when the sandbox program is missing; the messages of tools/sandbox/neno-sandbox when its guard cannot start;
#   the run-only options refused by neno build; the target names; neno test --target refused; the help text.
# usage: NENO=bin/neno MODEL=W.nmw REPO=. tests/cli/sandbox_switch.sh ; prints ok/bad per check, exit code = number of bad checks.
# NENO_BUILD_TOOL and NENO_ENGINE default to neno-build and neno-engine next to NENO. Every run has a time limit (perl alarm, the Mac has no timeout).
source "$(dirname "$0")/../http/lib.sh"
REPO=$(cd "$REPO" && pwd); NENO=$(cd "$(dirname "$NENO")" && pwd)/$(basename "$NENO")
export NENO_BUILD_TOOL=${NENO_BUILD_TOOL:-$(dirname "$NENO")/neno-build} NENO_ENGINE=${NENO_ENGINE:-$(dirname "$NENO")/neno-engine}
export NENO_ASSETS=${NENO_ASSETS:-$REPO/assets} NENO_PLUGINS=${NENO_PLUGINS:-$REPO/plugins} NENO_HOST=127.0.0.1
unset NENO_SANDBOX NENO_CACHE NENO_UPDATE_CHECK NENO_LOCK
H=$WORK/home; mkdir -p "$H/tools" "$WORK/tmp"; cp -R "$REPO/tools/sandbox" "$H/tools/"; export NENO_HOME=$H
lim() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }   # lim SECS command...: the command is stopped after SECS
has() { grep -q -- "$2" "$1" && echo yes || echo no; }
cd "$WORK" || exit 1

cat >hello.neno <<'EOF'
when the program starts
  log "hello from the app"
EOF
cat >pass.test.neno <<'EOF'
use the test plugin
when the program starts
  do "test.same" with "one is one", 1 and 1 as x
  do "test.done" as x
EOF
cat >fail.test.neno <<'EOF'
use the test plugin
when the program starts
  do "test.same" with "one is two", 1 and 2 as x
  do "test.done" as x
EOF

# the help text
"$NENO" help >help.log 2>&1
check help-off-switch "$(has help.log 'NENO_SANDBOX=off')" yes
check help-test-direct "$(has help.log 'neno test \[FILE|FOLDER\].*--direct')" yes
check help-developers "$(has help.log '^for model developers:')" yes
check help-target-name "$(has help.log 'linux-x86_64')" yes
check help-no-runtime "$(has help.log 'neno runtime')" no
check help-dev-is-run "$(has help.log 'the same as neno run --watch --time 0')" yes

# Unknown settings are refused even with a one-run override.
NENO_SANDBOX=maybe lim 30 "$NENO" run hello.neno --direct --model "$MODEL" >s.log 2>&1
check sandbox-bad-value-exit "$?" 2
check sandbox-bad-value-text "$(has s.log 'NENO_SANDBOX=maybe.*off.*on.*plain')" yes
check help-safety-words "$(has help.log 'Sandbox off: add --direct (neno run, neno dev, neno test), or set NENO_SANDBOX=off for every run.')" yes
check docs-safety-words "$(tr -d '`' <"$REPO/docs/safety.md" | grep -Fxq 'Sandbox off: add --direct (neno run, neno dev, neno test), or set NENO_SANDBOX=off for every run.' && echo yes || echo no)" yes

# options of neno build and the target names
for o in --time --forever --watch --direct --log; do
  v=; [ "$o" = --time ] && v=5
  "$NENO" build hello.neno $o $v >b.log 2>&1
  check "build-refuses$o" "$?" 2
  check "build-refuses$o-text" "$(has b.log "$o is an option of neno run")" yes
done
"$NENO" build hello.neno --target linux-x86_64 --time 5 >t.log 2>&1
check target-linux-x86_64-accepted "$(has t.log 'is an option of neno run')" yes
"$NENO" build hello.neno --target linux-x86 --time 5 >t.log 2>&1
check target-linux-x86-alias "$(has t.log 'is an option of neno run')" yes
# real builds: the documented name, its older alias and android-arm64 give ELF programs for the right machine
elfm() { od -An -tx1 -j18 -N2 "$1" 2>/dev/null | tr -d ' \n'; }   # e_machine: 3e00 x86-64, b700 arm64
lim 300 "$NENO" build hello.neno --target linux-x86_64 --model "$MODEL" -o app-x86_64 >t.log 2>&1
check build-linux-x86_64-exit "$?" 0
check build-linux-x86_64-elf "$(elfm app-x86_64)" 3e00
lim 300 "$NENO" build hello.neno --target linux-x86 --model "$MODEL" -o app-x86 >t.log 2>&1
check build-linux-x86-alias-exit "$?" 0
check build-linux-x86-alias-same "$(cmp -s app-x86 app-x86_64 && echo yes)" yes
lim 300 "$NENO" build hello.neno --target android-arm64 --model "$MODEL" -o app-android >t.log 2>&1
check build-android-arm64-exit "$?" 0
check build-android-arm64-elf "$(elfm app-android)" b700
"$NENO" build hello.neno --target bogus >t.log 2>&1
check target-bogus-exit "$?" 2
check target-bogus-text "$(has t.log 'unknown target bogus: use native, macos-arm64, linux-arm64, linux-x86_64 or android-arm64')" yes
"$NENO" test pass.test.neno --target linux-arm64 >t.log 2>&1
check test-target-exit "$?" 2
check test-target-text "$(has t.log 'neno test runs the tests on this machine')" yes

# the off switch on neno run
lim 300 "$NENO" run hello.neno --time 5 --model "$MODEL" >r.log 2>&1
check run-sandbox-exit "$?" 0
check run-sandbox-no-off-line "$(has r.log 'the sandbox is off')" no
NENO_SANDBOX=off lim 300 "$NENO" run hello.neno --time 5 --model "$MODEL" >r.log 2>&1
check run-env-off-exit "$?" 0
check run-env-off-line "$(has r.log 'neno: the sandbox is off (NENO_SANDBOX=off)')" yes
check run-env-off-host "$(has r.log 'a server listens on 127.0.0.1 (NENO_HOST)')" yes
check run-env-off-back-on "$(has r.log 'unset NENO_SANDBOX (or set NENO_SANDBOX=on)')" yes
check run-env-off-ran "$(has r.log 'hello from the app')" yes
(unset NENO_HOST; lim 300 "$NENO" run hello.neno --time 5 --direct --model "$MODEL" >r.log 2>&1)
check run-direct-line "$(has r.log 'neno: the sandbox is off for this run (--direct)')" yes
check run-direct-all-interfaces "$(has r.log 'listens on all network interfaces unless NENO_HOST is set')" yes

# neno dev --direct (forever: stopped by the time limit; its temporary files are in $WORK/tmp)
TMPDIR=$WORK/tmp lim 60 "$NENO" dev hello.neno --direct --model "$MODEL" >d.log 2>&1
pkill -f "$WORK/tmp" 2>/dev/null
check dev-direct-line "$(has d.log 'the sandbox is off for this run (--direct)')" yes
check dev-direct-ran "$(has d.log 'hello from the app')" yes

# neno test without the sandbox
lim 300 "$NENO" test pass.test.neno --direct --model "$MODEL" >t.log 2>&1
check test-direct-pass-exit "$?" 0
check test-direct-pass-line "$(has t.log 'the sandbox is off for this run (--direct)')" yes
check test-direct-pass-count "$(has t.log '1 passed, 0 failed')" yes
lim 300 "$NENO" test fail.test.neno --direct --model "$MODEL" >t.log 2>&1
check test-direct-fail-exit "$?" 1
check test-direct-fail-count "$(has t.log '0 passed, 1 failed')" yes
NENO_SANDBOX=off lim 300 "$NENO" test pass.test.neno --model "$MODEL" >t.log 2>&1
check test-env-off-exit "$?" 0
check test-env-off-line "$(has t.log 'the sandbox is off (NENO_SANDBOX=off)')" yes
lim 300 "$NENO" test pass.test.neno --model "$MODEL" >t.log 2>&1
check test-sandbox-exit "$?" 0

# the sandbox program is missing: an empty home, and neno copied where no tools/sandbox is above it
mkdir -p lone/bin empty; cp "$NENO" lone/bin/neno
NENO_HOME=$WORK/empty lim 300 lone/bin/neno run hello.neno --time 5 --model "$MODEL" >m.log 2>&1
check missing-run-exit "$?" 2
check missing-run-text "$(has m.log 'cannot find the sandbox program')" yes
check missing-run-fix "$(has m.log 'install Neno again')" yes
check missing-run-ways-out "$(has m.log 'add --direct (neno run, neno dev, neno test), or set NENO_SANDBOX=off')" yes
NENO_HOME=$WORK/empty lim 300 lone/bin/neno test pass.test.neno --model "$MODEL" >m.log 2>&1
check missing-test-exit "$?" 1
check missing-test-text "$(has m.log 'it was not built: cannot find the sandbox program')" yes
NENO_HOME=$WORK/empty lim 300 lone/bin/neno test pass.test.neno --direct --model "$MODEL" >m.log 2>&1
check missing-test-direct-runs "$?" 0

# tools/sandbox/neno-sandbox itself: the guard cannot start
cp -R "$REPO/tools/sandbox" sb2; rm -f sb2/neno.sb
if [ "$(uname -s)" = Darwin ]; then
  lim 30 sb2/neno-sandbox -t 5 /bin/echo hi >s.log 2>&1
  check sb-no-profile-exit "$?" 125
  check sb-no-profile-text "$(has s.log 'the sandbox profile .*neno.sb is missing')" yes
  check sb-no-profile-ways-out "$(has s.log 'or set NENO_SANDBOX=off for every run')" yes
  # neno-sandbox inside neno-sandbox: macOS refuses the inner one (it cannot even make its scratch folder)
  lim 30 "$REPO/tools/sandbox/neno-sandbox" -t 10 "$REPO/tools/sandbox/neno-sandbox" -t 5 /bin/echo hi >s.log 2>&1
  check sb-nested-exit "$?" 125
  check sb-nested-text "$(has s.log 'the program was not started')" yes
  check sb-nested-fix "$(has s.log 'run neno from a normal Terminal window')" yes
  check sb-nested-not-run "$(has s.log '^hi$')" no
else
  mkdir -p nobw; for t in sh bash env mktemp rm mkdir cat dirname uname perl sleep kill id; do p=$(command -v $t) && ln -sf "$p" nobw/$t; done
  PATH=$WORK/nobw lim 30 "$REPO/tools/sandbox/neno-sandbox" -t 5 /bin/echo hi >s.log 2>&1
  check sb-no-bwrap-exit "$?" 0
  check sb-no-bwrap-text "$(has s.log 'bubblewrap')" yes
  check sb-no-bwrap-ways-out "$(has s.log 'or set NENO_SANDBOX=off for every run')" yes
  NENO_SANDBOX=plain lim 30 "$REPO/tools/sandbox/neno-sandbox" -t 5 /bin/echo hi >s.log 2>&1
  check sb-plain-exit "$?" 0
fi
finish
