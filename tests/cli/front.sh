#!/bin/bash
# Parity of the Neno front end with the Rust shell: the same command lines, the same output on both streams and the same exit code.
# usage: tests/cli/front.sh RUST_NENO NENO_NENO MODEL.nmw ; run from the repository root. `neno new` is compared as a whole folder tree.
R=$(cd $(dirname $1) && pwd)/$(basename $1); N=$(cd $(dirname $2) && pwd)/$(basename $2); M=$3; W=$(mktemp -d)
export NENO_NO_UPDATE_CHECK=1 NENO_ASSETS=$PWD/assets NENO_TEMPLATES=$PWD/templates/new NENO_HOME=$W/home
mkdir -p $W/home/models; cp "$M" $W/home/models/default.nmw
bad=0; total=0
cases=("--version" "-V" "version" "help" "--help" "-h" "build --help" "run -h" "new --help" "info --help" "selftest --help" "" "frob" "new" "new a b" "info" "info /no/such" "info README.md" "info $M" "build" "build x.neno --jobs 0" "build x.neno -j" "build x.neno -j 3 --time" "build x.neno --plugins" "build x.neno --target" "build x.neno --target foo" "build x.neno --time abc" "build x.neno --bogus" "build a.neno b.neno" "build --yes" "build x.neno -o" "build x.neno --model /no/such.nmw" "frobnicate --version")
for c in "${cases[@]}"; do
  total=$((total+1))
  $R $c >$W/r.out 2>$W/r.err; rc=$?
  perl -e 'alarm shift; exec @ARGV' 60 $N $c >$W/n.out 2>$W/n.err; nc=$?
  if ! cmp -s $W/r.out $W/n.out || ! cmp -s $W/r.err $W/n.err || [ $rc != $nc ]; then bad=$((bad+1)); echo "DIFF [$c] rc $rc/$nc"; fi
done
mkdir $W/r $W/n
for n in demo-app demo-app "a b" a.b _x-1; do
  total=$((total+1))
  (cd $W/r && $R new "$n" >>$W/ro 2>>$W/re; echo $? >>$W/rc); (cd $W/n && perl -e 'alarm shift; exec @ARGV' 60 $N new "$n" >>$W/no 2>>$W/ne; echo $? >>$W/nc)
done
if ! diff -r $W/r $W/n >/dev/null || ! cmp -s $W/ro $W/no || ! cmp -s $W/re $W/ne || ! cmp -s $W/rc $W/nc; then bad=$((bad+1)); echo "DIFF in neno new"; fi
rm -rf $W
echo "front end: $total cases, $bad differing"
[ $bad = 0 ]
