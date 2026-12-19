#!/bin/bash
# `the argument N` works on this machine (the Mac reads the command line with sysctl): builds tests/cli/argument.neno, runs it with `-- hello world`, checks the two files.
# usage: tests/cli/argument.sh NENO MODEL.nmw ; run from the repository root. Prints PASS or FAIL; exit 1 on a failure.
N=$1; M=$2; W=$(mktemp -d); export NENO_NO_UPDATE_CHECK=1 NENO_NATIVE=$PWD/assets/native.txt
cp tests/cli/argument.neno $W/ ; here=$PWD
perl -e 'alarm shift; exec @ARGV' 600 "$N" build $here/tests/cli/argument.neno -o $W/app --model "$M" --plugins $here/plugins --yes >$W/build.log 2>&1 || { echo "FAIL: build"; tail -3 $W/build.log; exit 1; }
rm -f $here/tests/cli/argument.neno.lock
( cd $W && perl -e 'alarm shift; exec @ARGV' 20 ./app -- hello world >/dev/null 2>&1 )
a=$(cat $W/arg1.txt 2>/dev/null); b=$(cat $W/arg2.txt 2>/dev/null)
if [ "$a" = hello ] && [ "$b" = world ]; then echo "PASS: argument 1 is hello, argument 2 is world"; rm -rf $W; exit 0; fi
echo "FAIL: argument 1 is '$a', argument 2 is '$b' (files kept in $W)"; exit 1
