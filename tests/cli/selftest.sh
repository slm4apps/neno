#!/bin/bash
# `neno selftest` of the Neno `neno` against the Rust shell: the same lines and the same exit code; only the speed words at the end of the last line differ
# (the Rust engine is f32 on one thread, the Neno one is the integer engine program: `1 CPU thread, f32` against `1 CPU process, integers`, and the time).
# usage: tests/cli/selftest.sh RUST_NENO NENO_NENO ENGINE MODEL.nmw GOLDEN... ; run from the repository root. A damaged copy of each golden file (one token changed) is tried too.
R=$(cd $(dirname $1) && pwd)/$(basename $1); N=$(cd $(dirname $2) && pwd)/$(basename $2); E=$(cd $(dirname $3) && pwd)/$(basename $3); M=$4; shift 4
W=$(mktemp -d); export NENO_NO_UPDATE_CHECK=1 NENO_ASSETS=$PWD/assets NENO_ENGINE=$E
norm() { sed -E 's/ tokens in [0-9.]+s \(.*$/ tokens in T/'; }
bad=0; total=0
for g in "$@"; do
  python3 - "$g" "$W/bad.golden" <<'PY'
import sys
g = bytearray(open(sys.argv[1], 'rb').read()); g[len(g) // 2] ^= 1; open(sys.argv[2], 'wb').write(g)
PY
  for f in "$g" "$W/bad.golden" /no/such.golden; do
    total=$((total+1))
    perl -e 'alarm shift; exec @ARGV' 900 "$R" selftest "$M" "$f" 2>&1 | norm > $W/r.out; rc=${PIPESTATUS[0]}
    perl -e 'alarm shift; exec @ARGV' 900 "$N" selftest "$M" "$f" 2>&1 | norm > $W/n.out; nc=${PIPESTATUS[0]}
    if ! cmp -s $W/r.out $W/n.out || [ $rc != $nc ]; then bad=$((bad+1)); echo "DIFF [$f] rc $rc/$nc"; diff $W/r.out $W/n.out | head -4; fi
  done
done
rm -rf $W
echo "selftest: $total cases, $bad differing"
[ $bad = 0 ]
