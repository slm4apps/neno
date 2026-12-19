#!/bin/bash
# `neno runtime build` of the Neno `neno` against the Rust shell: the sections file must be byte equal.
# usage: tests/cli/runtime_build.sh RUST_NENO NENO_NENO BUILD_TOOL ENGINE MODEL.nmw ; run from the repository root. Prints EQUAL or DIFFERENT; exit 1 on a difference.
R=$(cd $(dirname $1) && pwd)/$(basename $1); N=$(cd $(dirname $2) && pwd)/$(basename $2)
B=$(cd $(dirname $3) && pwd)/$(basename $3); E=$(cd $(dirname $4) && pwd)/$(basename $4); M=$5
W=$(mktemp -d); export NENO_NO_UPDATE_CHECK=1 NENO_ASSETS=$PWD/assets
mkdir $W/plugins
for p in server store json reply request rows system bytes text login crypto; do cp plugins/$p.neno $W/plugins/; done
cp plugins/abi.txt plugins/groups.txt $W/plugins/      # the Neno build reads the operation table and the groups from the plugins folder (the Rust shell has them inside)
cp tools/native/runloop.neno $W/runloop.neno
args=(runtime build --model "$M" --loop $W/runloop.neno --plugins $W/plugins --values tools/native/values.neno --bytes plugins/bytes.neno)
NENO_HOME=$W/h1 perl -e 'alarm shift; exec @ARGV' 900 "$R" "${args[@]}" --out $W/rust.txt >$W/rust.log 2>&1; rc=$?
rm -f $W/plugins/*.lock $W/*.lock
NENO_HOME=$W/h2 NENO_BUILD_TOOL=$B NENO_ENGINE=$E perl -e 'alarm shift; exec @ARGV' 900 "$N" "${args[@]}" --out $W/neno.txt >$W/neno.log 2>&1; nc=$?
if [ $rc = 0 ] && [ $nc = 0 ] && cmp -s $W/rust.txt $W/neno.txt; then echo "runtime build: EQUAL ($(wc -c < $W/neno.txt | tr -d ' ') bytes, $(grep -c '^U ' $W/neno.txt) units)"; rm -rf $W; exit 0; fi
echo "runtime build: DIFFERENT (rc $rc / $nc)"; tail -3 $W/rust.log; tail -3 $W/neno.log; cmp $W/rust.txt $W/neno.txt | head -2; echo "files kept in $W"; exit 1
