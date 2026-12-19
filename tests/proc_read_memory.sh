#!/bin/bash
# M5 check: `proc.read all` on 50 MB of child output keeps the resident memory under 3 times the output (measured 2.7 times: old buffers, the whole last buffer and the exact copy of the result).
# Builds tests/proc_read_big.test.neno, runs it with a watchdog that samples the resident memory of the program every 0.1 s and kills it at 2 GB.
# Usage: NENO=path/to/neno MODEL=path/to/model.nmw bash tests/proc_read_memory.sh [LIMIT_PERCENT_OF_SIZE (default 300)]
set -u
REPO="$(cd "$(dirname "$0")/.." && pwd)"
NENO="${NENO:?set NENO}"; MODEL="${MODEL:?set MODEL}"
LIMIT_PCT="${1:-300}"
SIZE=52428800
WORK="$(mktemp -d "${TMPDIR:-/tmp}/proc-read-mem-XXXXXX")"
trap 'kill $(jobs -p) 2>/dev/null; rm -rf "$WORK"' EXIT
cp "$REPO/tests/proc_read_big.test.neno" "$WORK/big.neno"
(cd "$WORK" && perl -e 'alarm 600; exec @ARGV' "$NENO" build big.neno -o big --model "$MODEL" --plugins "$REPO/plugins" > build.log 2>&1) || { echo "FAIL build"; tail -5 "$WORK/build.log"; exit 1; }
# the peak comes from time(1) (macOS: -l, bytes; Linux: -v, kilobytes); the watchdog samples the program's resident memory too and kills it at 2 GB
if [ "$(uname)" = "Darwin" ]; then TFLAG=-l; else TFLAG=-v; fi
(cd "$WORK" && perl -e 'alarm 300; exec @ARGV' /usr/bin/time $TFLAG ./big > run.log 2> time.log; echo $? > exit.code) &
while [ ! -f "$WORK/exit.code" ]; do
  kb=$(ps -axo rss=,command= | grep "[.]/big" | awk '{ if ($1 > m) m = $1 } END { print m + 0 }')
  if [ "$kb" -gt 2000000 ]; then pkill -9 -f "[.]/big"; echo "FAIL killed at 2 GB resident"; exit 1; fi
  sleep 0.05
done
code=$(cat "$WORK/exit.code")
if [ "$(uname)" = "Darwin" ]; then bytes=$(awk '/maximum resident set size/ { print $1 }' "$WORK/time.log"); else bytes=$(( $(awk '/Maximum resident set size/ { print $NF }' "$WORK/time.log") * 1024 )); fi
peak=$((bytes / 1024))
pct=$((bytes * 100 / SIZE))
echo "program exit $code; peak resident $((peak / 1024)) MiB for $((SIZE / 1048576)) MiB of output = $pct percent (limit $LIMIT_PCT)"
echo "checks ok: $(grep -c '^ok' "$WORK/run.log")"
grep "^bad" "$WORK/run.log"
if [ "$code" != "0" ]; then echo "FAIL program"; exit 1; fi
if [ "$pct" -gt "$LIMIT_PCT" ]; then echo "FAIL memory"; exit 1; fi
echo "PASS"
