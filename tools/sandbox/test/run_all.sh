#!/bin/bash
# Sandbox checks (Mac host). Everything started here stops itself: the sandbox has a timeout and a trap.
set -u
fail=0
check() { [ "$2" = "$3" ] || { echo "FAIL $1: got '$2', want '$3'"; fail=1; }; }
here="$(cd "$(dirname "$0")/.." && pwd)"; root="$(cd "$here/../.." && pwd)"
w=/private/tmp/neno-w3; rm -rf $w; mkdir -p $w
# the Mac host build of the test program needs build-host.sh of the 0.1 C runtime, which is private now: NENO_BUILD_HOST=path/to/build-host.sh
[ -n "${NENO_BUILD_HOST:-}" ] && [ -x "$NENO_BUILD_HOST" ] || { echo "run_all.sh: set NENO_BUILD_HOST to the 0.1 build-host.sh (not part of this repository)" >&2; exit 2; }
"$NENO_BUILD_HOST" hello $w/hello >/dev/null || exit 1
clang -arch arm64 -o $w/never_exits "$here/test/never_exits.c" && clang -arch arm64 -o $w/connect_out "$here/test/connect_out.c" || exit 1

echo "== 1. server answers inside the sandbox, client on the host"
"$here/neno-sandbox" -t 8 $w/hello/app > $w/server.log 2>&1 &
sp=$!
for i in $(seq 1 20); do grep -q routes $w/server.log 2>/dev/null && break; /bin/sleep 0.25; done
echo "server says: $(head -1 $w/server.log)"
g1=$(curl -s --max-time 3 -i http://127.0.0.1:8080/ | tr -d '\r' | sed -n '1p;$p' | paste -sd' ' -); echo "GET / -> $g1"
g2=$(curl -s --max-time 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/x); echo "GET /x -> $g2"
check "GET /" "$g1" "HTTP/1.1 200 OK Hello, world"; check "GET /x" "$g2" "404"
kill $sp 2>/dev/null; wait $sp 2>/dev/null
/bin/sleep 0.5
l1=$(lsof -nP -iTCP:8080 -sTCP:LISTEN 2>/dev/null | wc -l | tr -d ' '); echo "listeners on 8080 after the sandbox is stopped: $l1"; check "listeners" "$l1" "0"

echo "== 2. forced timeout leaves nothing behind"
start=$(date +%s)
"$here/neno-sandbox" -t 2 $w/never_exits; st=$?; secs=$(( $(date +%s) - start )); echo "exit status: $st  after $secs s"
p1=$(pgrep -f "$w/never_exits" | wc -l | tr -d ' '); d1=$(ls -d /private/tmp/neno-sandbox.* 2>/dev/null | wc -l | tr -d ' ')
echo "leftover never_exits processes: $p1"; echo "leftover scratch dirs: $d1"
check "timeout status" "$st" "124"; check "leftover processes" "$p1" "0"; check "leftover scratch" "$d1" "0"; [ "$secs" -le 4 ] || { echo "FAIL timeout took $secs s"; fail=1; }

echo "== 3. outbound network is blocked inside, open outside"
python3 -u -c "
import socket
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR,1); s.bind(('127.0.0.1',18099)); s.listen(5); s.settimeout(8)
try:
    while True: s.accept()
except Exception: pass
" &
lp=$!
/bin/sleep 0.5
echo "-- outside the sandbox:"; $w/connect_out 18099
echo "-- inside the sandbox:";  in=$("$here/neno-sandbox" -t 5 $w/connect_out 18099); echo "$in"
kill $lp 2>/dev/null; wait $lp 2>/dev/null
check "outbound inside" "$(echo "$in" | grep outbound | sed 's/.*-> //')" "blocked"; check "loopback inside" "$(echo "$in" | grep loopback | sed 's/.*-> //')" "connected"
if [ $fail = 0 ]; then echo "sandbox gate: PASS"; exit 0; else echo "sandbox gate: FAIL"; exit 1; fi
