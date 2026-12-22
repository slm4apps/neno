#!/bin/bash
# The lock file, seen from outside (release 0.2.2, docs/reference.md "Lock files"):
#   --repin updates every part (pin, changed plugin old -> new, unused plugin dropped, keys of another model dropped);
#   --forget-yes clears the accepted lines; --no-lock and NENO_LOCK=off read and write nothing and say so in one line;
#   every refusal names the command that fixes it; the help text names the switches.
# usage: NENO=bin/neno MODEL=W.nmw REPO=. tests/cli/lock_switch.sh ; prints ok/bad per check, exit code = number of bad checks.
# NENO_BUILD_TOOL and NENO_ENGINE default to neno-build and neno-engine next to NENO. Every run has a time limit (perl alarm).
source "$(dirname "$0")/../http/lib.sh"
REPO=$(cd "$REPO" && pwd); NENO=$(cd "$(dirname "$NENO")" && pwd)/$(basename "$NENO")
export NENO_BUILD_TOOL=${NENO_BUILD_TOOL:-$(dirname "$NENO")/neno-build} NENO_ENGINE=${NENO_ENGINE:-$(dirname "$NENO")/neno-engine}
export NENO_ASSETS=${NENO_ASSETS:-$REPO/assets} NENO_PLUGINS=${NENO_PLUGINS:-$REPO/plugins} NENO_HOST=127.0.0.1 NENO_UPDATE_CHECK=off
unset NENO_LOCK NENO_SANDBOX NENO_CACHE NENO_UPDATE_CHECK
H=$WORK/home; mkdir -p "$H/tools"; cp -R "$REPO/tools/sandbox" "$H/tools/"; export NENO_HOME=$H
[ -d "${NENO_CACHE_FROM:-}" ] && cp -R "$NENO_CACHE_FROM" "$H/cache"   # optional: a warm line cache
lim() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }
has() { grep -q -- "$2" "$1" && echo yes || echo no; }
nb() { lim 300 "$NENO" build "$@" --model "$MODEL" --yes >b.log 2>&1; }
cd "$WORK" || exit 1
mkdir -p plugins
cat >app.neno <<'EOF'
use the greet plugin
when the program starts
  do "greet.word" with 0 as word
  log the word
EOF
cat >plain.neno <<'EOF'
when the program starts
  log "hello from the app"
EOF
cat >plugins/greet.neno <<'EOF'
define "greet.word" taking unused
  give back "hello"
EOF
cat >pass.test.neno <<'EOF'
use the test plugin
when the program starts
  do "test.same" with "one is one", 1 and 1 as x
  do "test.done" as x
EOF

# the help text
"$NENO" help >help.log 2>&1
check help-no-lock "$(has help.log 'NENO_LOCK=off')" yes
check help-forget-yes "$(has help.log 'forget-yes')" yes
check help-repin "$(has help.log 'repin updates the version, model and plugin pins')" yes

# a first build writes the pin and the plugin line
nb app.neno -o app; check first-build "$?" 0
check first-pin "$(head -n 1 app.neno.lock | cut -d' ' -f1,3)" "neno model"
check first-plugin "$(grep -c '^plugin greet ' app.neno.lock)" 1
old=$(grep '^plugin greet ' app.neno.lock | cut -d' ' -f3)

# a changed plugin is refused, and the message names the fix
printf 'define "greet.word" taking unused\n  give back "hi"\n' >plugins/greet.neno
cp app.neno.lock before.lock
nb app.neno -o app; check changed-refused "$?" 2
check changed-names-fix "$(has b.log 'neno build app.neno --repin')" yes
check changed-lock-same "$(cmp -s before.lock app.neno.lock && echo same)" same
# --repin records it, old -> new
nb app.neno -o app --repin; check repin-plugin-exit "$?" 0
new=$(grep '^plugin greet ' app.neno.lock | cut -d' ' -f3)
check repin-plugin-new "$([ -n "$new" ] && [ "$new" != "$old" ] && echo moved)" moved
check repin-plugin-says "$(has b.log "greet plugin sha256 $old -> $new")" yes
nb app.neno -o app; check after-repin-builds "$?" 0

# an unused plugin is dropped by --repin (and kept by a plain build)
cp plain.neno app2.neno; cp app.neno.lock app2.neno.lock
nb app2.neno -o app2; check unused-kept-plain "$(grep -c '^plugin greet ' app2.neno.lock)" 1
nb app2.neno -o app2 --repin; check unused-repin-exit "$?" 0
check unused-dropped "$(grep -c '^plugin greet ' app2.neno.lock)" 0
check unused-says "$(has b.log 'greet plugin is no longer used')" yes

# accepted lines: --forget-yes clears them, --repin drops those of another model
printf '1f 2a\n' >>app.neno.lock
nb app.neno -o app --forget-yes; check forget-exit "$?" 0
check forget-says "$(has b.log 'forgotten in app.neno.lock')" yes
check forget-gone "$(grep -c '^1f 2a$' app.neno.lock)" 0
check forget-keeps-plugin "$(grep -c '^plugin greet ' app.neno.lock)" 1
printf '1f 2a\n' >>app.neno.lock
nb app.neno -o app --repin; check repin-keys-exit "$?" 0
check repin-keys-gone "$(grep -c '^1f 2a$' app.neno.lock)" 0

# the pin: another version, another model; each message names the command, --repin moves it
pin=$(head -n 1 app.neno.lock)
{ echo "neno 0.1.9 model abc"; tail -n +2 app.neno.lock; } >x && mv x app.neno.lock
nb app.neno -o app; check pin-version-refused "$?" 2
check pin-version-fix "$(has b.log 'neno build app.neno --repin')" yes
nb app.neno -o app --repin; check pin-version-repin "$?" 0
check pin-version-moved "$(head -n 1 app.neno.lock)" "$pin"
{ echo "$(echo "$pin" | cut -d' ' -f1-3) 0000000000000000000000000000000000000000000000000000000000000000"; tail -n +2 app.neno.lock; } >x && mv x app.neno.lock
nb app.neno -o app; check pin-model-refused "$?" 2
check pin-model-fix "$(has b.log 'neno build app.neno --repin')" yes
nb app.neno -o app --repin; check pin-model-repin "$?" 0

# --no-lock and NENO_LOCK=off: nothing read or written, one line says so
cp app.neno.lock keep.lock
printf 'define "greet.word" taking unused\n  give back "hey"\n' >plugins/greet.neno
nb app.neno -o app --no-lock; check nolock-exit "$?" 0
check nolock-says "$(has b.log 'this build is not pinned')" yes
check nolock-lock-same "$(cmp -s keep.lock app.neno.lock && echo same)" same
NENO_LOCK=off nb app.neno -o app; check env-off-exit "$?" 0
check env-off-says "$(has b.log 'NENO_LOCK')" yes
check env-off-lock-same "$(cmp -s keep.lock app.neno.lock && echo same)" same
NENO_LOCK=on nb app.neno -o app; check env-on-refuses "$?" 2
NENO_LOCK=maybe nb app.neno -o app --no-lock; check lock-bad-value-exit "$?" 2
check lock-bad-value-text "$(has b.log 'NENO_LOCK=maybe.*off.*on')" yes
check lock-bad-value-unchanged "$(cmp -s keep.lock app.neno.lock && echo same)" same

cache=$(ls "$H"/cache/lines-*.bin | head -n 1)
cp "$cache" saved-cache
NENO_CACHE=off nb plain.neno -o plain --no-lock; check cache-off-build "$?" 0
check cache-off-says "$(grep -c 'line cache is off' b.log)" 1
check cache-off-uncached "$(has b.log 'cached)')" no
check cache-off-unchanged "$(cmp -s "$cache" saved-cache && echo same)" same
rm -f "$cache"
NENO_CACHE=off nb plain.neno -o plain --no-lock; check cache-off-no-file "$([ -e "$cache" ] && echo made || echo none)" none
NENO_CACHE=on nb plain.neno -o plain --no-lock; check cache-on-file "$([ -e "$cache" ] && echo made || echo none)" made
rm -f plain.neno.lock
nb plain.neno -o plain --no-lock; check nolock-no-file "$([ -e plain.neno.lock ] && echo made || echo none)" none
NENO_LOCK=off nb app.neno -o app --repin; check off-repin-refused "$?" 2
check off-repin-says "$(has b.log 'cannot repin with the lock off')" yes
nb app.neno -o app --no-lock --forget-yes; check off-forget-refused "$?" 2

# run and test take the switch too
lim 120 "$NENO" run plain.neno --model "$MODEL" --yes --time 5 --direct --no-lock >r.log 2>&1
check run-nolock-says "$(has r.log 'this build is not pinned')" yes
check run-nolock-no-file "$([ -e plain.neno.lock ] && echo made || echo none)" none
printf '1f 2a\n' >>app.neno.lock
lim 120 "$NENO" run app.neno --model "$MODEL" --yes --time 5 --direct --forget-yes >r.log 2>&1
check run-forget-says "$(grep -c 'forgotten in app.neno.lock' r.log)" 1
check run-forget-gone "$(grep -c '^1f 2a$' app.neno.lock)" 0
lim 300 "$NENO" test pass.test.neno --model "$MODEL" --direct --no-lock >t.log 2>&1
check test-nolock-exit "$?" 0
check test-nolock-no-file "$([ -e pass.test.neno.lock ] && echo made || echo none)" none

# A fresh plugin change is accepted at dev startup, but a second change on the watch loop is not.
printf 'define "greet.word" taking unused\n  give back "start"\n' >plugins/greet.neno
lim 90 "$NENO" dev app.neno --model "$MODEL" --yes --repin >dev.log 2>&1 &
PID=$!
for i in $(seq 1 100); do grep -q 'neno: watching' dev.log && break; sleep 0.2; done
check dev-repin-initial "$(has dev.log 'greet plugin sha256')" yes
cp app.neno.lock dev.lock
printf 'define "greet.word" taking unused\n  give back "next"\n' >plugins/greet.neno
printf '\n# a source edit\n' >>app.neno
for i in $(seq 1 100); do grep -q 'not rebuilt' dev.log && break; sleep 0.2; done
check dev-repin-rebuild-refused "$(has dev.log 'the greet plugin changed')" yes
check dev-repin-once "$(grep -c 'greet plugin sha256' dev.log)" 1
check dev-repin-lock-unchanged "$(cmp -s dev.lock app.neno.lock && echo same)" same
kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null; PID=""
finish
