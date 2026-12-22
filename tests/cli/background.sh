#!/bin/bash
# A background task of a server runs beside it: builds tests/cli/background.neno, starts it with no request, checks that tick.txt exists within 2 seconds and that `/` answers.
# usage: tests/cli/background.sh NENO MODEL.nmw ; run from the repository root. Prints PASS or FAIL; exit 1 on a failure.
N=$1; M=$2; W=$(mktemp -d); export NENO_UPDATE_CHECK=off NENO_NATIVE=$PWD/assets/native.txt NENO_ASSETS=${NENO_ASSETS:-$PWD/assets}
here=$PWD
perl -e 'alarm shift; exec @ARGV' 600 "$N" build $here/tests/cli/background.neno -o $W/app --model "$M" --plugins $here/plugins --yes >$W/build.log 2>&1 || { echo "FAIL: build"; tail -3 $W/build.log; exit 1; }
rm -f $here/tests/cli/background.neno.lock
( cd $W && perl -e 'alarm shift; exec @ARGV' 20 ./app >$W/run.log 2>&1 & )
seen=no; i=0
while [ $i -lt 20 ]; do
  [ -f $W/tick.txt ] && { seen=yes; break; }
  sleep 0.1; i=$((i+1))
done
ok_http=$(curl -s -m 2 http://127.0.0.1:8491/ || true)
pkill -f "$W/app" 2>/dev/null || true
if [ "$seen" = yes ] && [ "$ok_http" = hello ]; then echo "PASS: the background task wrote tick.txt within 2 seconds and / answered hello"; rm -rf $W; exit 0; fi
echo "FAIL: tick.txt seen=$seen, / answered '$ok_http' (files kept in $W)"; exit 1
