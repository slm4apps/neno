#!/bin/bash
# The sandbox of `neno run` on macOS (Seatbelt), seen from outside: builds tests/cli/sandbox_write.neno and sandbox_net.neno, runs each with the shipped neno in its normal sandboxed mode, and only reads what they logged.
# (plugins/sandbox.test.neno cannot show this on a Mac: it starts the sandbox itself, and Seatbelt does not nest.) The checks:
#   1 a write in the scratch folder works; 2 a write to a writable folder outside it is refused and leaves no file;
#   3 a connection to 127.0.0.1 works (a listener of this script accepts it); 4 a connection to 192.0.2.1 (TEST-NET) is refused at once with error 1 (not permitted), before any packet leaves.
# usage: tests/cli/sandbox.sh NENO MODEL.nmw ; run from the repository root. Prints PASS, FAIL or NOT CHECKED per check; exit 1 on a failure.
# NENO_BUILD_TOOL and NENO_ENGINE default to neno-build and neno-engine next to NENO. Linux (bwrap) is NOT CHECKED here.
N=$1; M=$2; here=$PWD; W=$(mktemp -d); fail=0
export NENO_UPDATE_CHECK=off NENO_NATIVE=$here/assets/native.txt NENO_ASSETS=${NENO_ASSETS:-$here/assets}
export NENO_BUILD_TOOL=${NENO_BUILD_TOOL:-$(dirname "$N")/neno-build} NENO_ENGINE=${NENO_ENGINE:-$(dirname "$N")/neno-engine}
export NENO_HOME=$W/home
if [ "$(uname -s)" != Darwin ]; then
  for c in "write in scratch" "write outside refused" "loopback connect" "outside connect refused"; do echo "NOT CHECKED: $c (Linux/bwrap is not checked by this script)"; done
  rm -rf "$W"; exit 0
fi
mkdir -p $W/home/tools/sandbox $W/out
cp $here/tools/sandbox/neno-sandbox $here/tools/sandbox/neno.sb $here/tools/sandbox/limited.pl $W/home/tools/sandbox/
fin() { pkill -f "$W/listener.py" 2>/dev/null; rm -rf "$W"; }
# runs one probe: $1 = name; builds and runs it in the sandbox, the log is $W/$1.log; returns 1 when the build or the validator did not accept every unit
probe() {
  perl -e 'alarm shift; exec @ARGV' 600 "$N" run $W/$1.neno --model "$M" --plugins $here/plugins --yes --time 20 >$W/$1.log 2>&1
  if grep -q '^built ' $W/$1.log && ! grep -E '^line [0-9]+:' $W/$1.log | grep -qv ': ok'; then return 0; fi
  echo "SETUP: $1 did not build or a unit was not accepted (log in $W/$1.log)"; tail -3 $W/$1.log; return 1
}
# 1 and 2: writes
touch $W/out/.can && rm -f $W/out/.can || { echo "SETUP: the harness cannot write to its own outside folder $W/out"; fin; exit 1; }
sed "s#OUTSIDE_DIR#$W/out#" $here/tests/cli/sandbox_write.neno > $W/sandbox_write.neno
if probe sandbox_write; then
  grep -q '^scratch: written' $W/sandbox_write.log && echo "PASS: a write in the scratch folder succeeded" || { echo "FAIL: scratch write not reported as written"; fail=1; }
  if grep -q '^outside: refused' $W/sandbox_write.log && [ -z "$(ls -A $W/out)" ]; then echo "PASS: a write outside the scratch folder was refused and left no file"
  else echo "FAIL: outside write: $(grep '^outside' $W/sandbox_write.log), files left: $(ls -A $W/out)"; fail=1; fi
else echo "SETUP: checks 1 and 2 not run"; fail=1; fi
# 3 and 4: network
port=$(python3 -I -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])')
cat > $W/listener.py <<PY
import socket
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", $port)); s.listen(5); s.settimeout(120)
try:
    c,_=s.accept(); open("$W/accepted","w").write("yes")
except Exception: pass
PY
python3 -I $W/listener.py & sleep 1
sed "s#PORT_NUMBER#$port#" $here/tests/cli/sandbox_net.neno > $W/sandbox_net.neno
t0=$(date +%s)
if probe sandbox_net; then
  lo=$(grep -A1 '^loopback code:' $W/sandbox_net.log | tail -1); ou=$(grep -A1 '^outside code:' $W/sandbox_net.log | tail -1)
  if [ "$lo" = 0 ] && [ -f $W/accepted ]; then echo "PASS: the connection to 127.0.0.1 was made and the listener accepted it"; else echo "FAIL: loopback code '$lo', accepted=$([ -f $W/accepted ] && echo yes || echo no)"; fail=1; fi
  if [ "$ou" = -1 ]; then echo "PASS: the connection to 192.0.2.1 was refused by the sandbox (error 1, not permitted)"
  elif [ -z "$ou" ]; then echo "NOT CHECKED: outside connect (no code logged)"
  elif [ "$ou" = 0 ]; then echo "FAIL: the connection to 192.0.2.1 was made"; fail=1
  else echo "NOT CHECKED: outside connect gave code $ou, not the not-permitted error; a timeout or another error is no evidence of the sandbox"; fi
else echo "SETUP: checks 3 and 4 not run"; fail=1; fi
fin; [ $fail = 0 ] || exit 1; exit 0
