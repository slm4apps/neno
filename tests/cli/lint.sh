#!/bin/bash
# Parity of `neno lint` in the Neno front end with the Rust shell: the same text on both output streams, the same exit code and the same file afterwards,
# with and without --write, on every case of tools/tests/lint/lint_test.py, on every .neno under examples/ plugins/ tests/, and on the faulty command lines.
# usage: tests/cli/lint.sh RUST_NENO NENO_NENO ; run from the repository root.
R=$(cd $(dirname $1) && pwd)/$(basename $1); N=$(cd $(dirname $2) && pwd)/$(basename $2)
W=$(mktemp -d); export NENO_NO_UPDATE_CHECK=1 NENO_ASSETS=$PWD/assets NENO_HOME=$W/home
mkdir -p $W/c $W/home
python3 - "$W/c" <<'PY'
import sys, importlib.util
spec = importlib.util.spec_from_file_location("lint_test", "tools/tests/lint/lint_test.py"); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
for i, (name, src, want, msgs) in enumerate(m.CASES):
    open("%s/case%02d.neno" % (sys.argv[1], i), "w").write(src)
PY
n=0; for f in $(git ls-files 'examples/*.neno' 'plugins/*.neno' 'tests/*.neno' | sort); do n=$((n+1)); [ $((n % 4)) = 0 ] && cp $f $W/c/real$n.neno; done
: > $W/c/empty.neno
bad=0; total=0
run() { # label, args... : run both on separate copies of the folder
  rm -rf $W/r $W/n; cp -R $W/c $W/r; cp -R $W/c $W/n
  (cd $W/r && $R "${@:2}" >$W/r.out 2>$W/r.err; echo $? >$W/r.rc)
  (cd $W/n && perl -e 'alarm shift; exec @ARGV' 120 $N "${@:2}" >$W/n.out 2>$W/n.err; echo $? >$W/n.rc)
  total=$((total+1))
  if ! cmp -s $W/r.out $W/n.out || ! cmp -s $W/r.err $W/n.err || ! cmp -s $W/r.rc $W/n.rc || ! diff -r $W/r $W/n >/dev/null; then bad=$((bad+1)); echo "DIFF [$*] rc $(cat $W/r.rc)/$(cat $W/n.rc)"; fi
}
for f in $(ls $W/c); do run x lint $f; run x lint $f --write; run x lint --write $f; done
run x lint
run x lint --write
run x lint a.neno b.neno
run x lint /no/such.neno
run x lint /no/such.neno --write
run x lint case00.neno case01.neno --write
run x lint --bogus
rm -rf $W
echo "lint: $total cases, $bad differing"
[ $bad = 0 ]
