#!/bin/bash
# Shared helpers for the end to end tests of the server features (Linux only: a 0.2 program runs on Linux).
# Needs: NENO (the neno binary), MODEL (the .nmw file), REPO (the folder with examples/ and plugins/), curl.
# Every check prints `ok NAME` or `bad NAME` with `  got ...` and `  want ...`; the script ends with `neno.http.done`; the exit code is the number of bad checks.
NENO=${NENO:?set NENO}; MODEL=${MODEL:?set MODEL}; REPO=${REPO:?set REPO}
export NENO_UPDATE_CHECK=off   # the tests never ask the network whether a newer Neno exists
WORK=$(mktemp -d /tmp/neno-http.XXXXXX); BAD=0; PID=""
cleanup() { [ -n "$PID" ] && kill "$PID" 2>/dev/null; wait 2>/dev/null; rm -rf "$WORK"; }   # a started server always stops
trap cleanup EXIT
export NENO_HOME="${NENO_HOME:-$WORK/home}"   # line and engine caches stay in the test folder, never in ~/.neno
check() { # NAME GOT WANT
  if [ "$2" == "$3" ]; then echo "ok $1"; else echo "bad $1"; echo "  got $2"; echo "  want $3"; BAD=$((BAD+1)); fi; }
build() { # SOURCE OUTNAME [extra neno options]: builds into $WORK, prints nothing but the exit code
  local src=$1 out=$2; shift 2
  (cd "$(dirname "$src")" && "$NENO" build "$src" -o "$WORK/$out" --model "$MODEL" --plugins "$REPO/plugins" "$@" >"$WORK/$out.build.log" 2>&1); echo $?; }
LAPSE=()   # "timeout 120" where timeout exists (Linux, or gtimeout from coreutils on a Mac); a Mac without either has no limit (stop and cleanup kill the server)
command -v timeout >/dev/null && LAPSE=(timeout 120) || { command -v gtimeout >/dev/null && LAPSE=(gtimeout 120); }
start() { # OUTNAME PORT [VAR=value ...]: starts the program on 127.0.0.1:PORT from $WORK and waits until it answers
  local out=$1 port=$2; shift 2
  (cd "$WORK" && env NENO_HOST=127.0.0.1 NENO_PORT=$port NENO_DB=$out.db NENO_SECRET=testsecret-0123456789abcdef "$@" "${LAPSE[@]}" "./$out" >"$WORK/$out.log" 2>&1 &)
  for i in $(seq 1 50); do curl -s -o /dev/null -m 1 "http://127.0.0.1:$port/" && break; sleep 0.2; done
  PID=$(pgrep -f "^[a-z]*timeout 120 ./$out|^./$out" | head -1); }
stop() { pkill -f "^[a-z]*timeout 120 ./$1" 2>/dev/null; pkill -f "^./$1" 2>/dev/null; sleep 0.3; PID=""; }
code() { curl -s -o /dev/null -m 5 -w '%{http_code}' "$@"; }          # status of a request: code -X POST URL
body() { curl -s -m 5 "$@"; }                                        # body of a request
header() { local n=$1; shift; curl -s -D - -o /dev/null -m 5 "$@" | tr -d '\r' | grep -i "^$n:" | head -1 | sed 's/^[^:]*: *//'; }   # header NAME curl-args...
finish() { echo "neno.http.done"; exit $BAD; }
