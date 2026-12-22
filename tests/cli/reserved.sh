#!/bin/bash
# A reserved word as a name (docs/reserved-words.md) blocks nothing that the model reads and links: names that built before
# still build. When the build stops anyway (a line not read, the link step), `neno build` also names the reserved word and the
# fix, exit code 1 (docs/reference.md, "Exit codes"). The checks: 1 `first` as a held value: exit 1 and the fix named; 2 the
# same with --yes: exit 1, nothing built (the linker stops inside plugins/linkcmd.neno, "ln.fail", so the fix is not named there
# yet); 3 `first_one` builds, no fix said; 4 the word `first`
# inside quotes builds; 5 a reserved word the model reads (`a`, as in tests/calculate.test.neno) still builds, no fix said.
# The words found are tested in plugins/lint.test.neno ("lint.reserved name").
# usage: tests/cli/reserved.sh NENO MODEL.nmw ; run from the repository root. Prints PASS or FAIL per check; exit 1 on a failure.
# NENO_BUILD_TOOL and NENO_ENGINE default to neno-build and neno-engine next to NENO. Nothing is run: only built.
N=$1; M=$2; here=$PWD; W=$(mktemp -d); fail=0
export NENO_UPDATE_CHECK=off NENO_NATIVE=$here/assets/native.txt NENO_ASSETS=${NENO_ASSETS:-$here/assets}
export NENO_BUILD_TOOL=${NENO_BUILD_TOOL:-$(dirname "$N")/neno-build} NENO_ENGINE=${NENO_ENGINE:-$(dirname "$N")/neno-engine}
src() { printf 'serve on port 8080\n\nwhen someone GETs /len\n  remember the name in the query as name\n  remember the length of the name as %s\n  reply with the %s\n' "$1" "$1"; }
build() { o=$1; shift; perl -e 'alarm shift; exec @ARGV' 600 "$N" build "$W/$o.neno" -o "$W/$o" --model "$M" --plugins "$here/plugins" --no-lock "$@" >"$W/$o.log" 2>&1; }
ok() { echo "PASS: $1"; }
bad() { echo "FAIL: $1"; tail -3 "$W/$2.log"; fail=1; }
want='neno: line 5: "first" is a reserved word and cannot name a held value; pick another name, for example "first_one" or "my_first" (see docs/reserved-words.md)'
src first > $W/first.neno
build first; rc=$?
if [ $rc -eq 1 ] && grep -qxF "$want" $W/first.log && [ ! -e $W/first ]; then ok "first as a held value: exit 1, the fix named"; else bad "first as a held value (exit $rc)" first; fi
cp $W/first.neno $W/firsty.neno
build firsty --yes; rc=$?
if [ $rc -eq 1 ] && [ ! -e $W/firsty ]; then ok "first with --yes: exit 1, nothing built"; else bad "first with --yes (exit $rc)" firsty; fi
src first_one > $W/first_one.neno
if build first_one && [ -x $W/first_one ] && ! grep -q 'reserved word' $W/first_one.log; then ok "first_one builds"; else bad "first_one builds" first_one; fi
printf 'serve on port 8080\n\nwhen someone GETs /len\n  reply with "first as first"\n' > $W/quoted.neno
if build quoted && [ -x $W/quoted ]; then ok "first inside quotes builds"; else bad "first inside quotes builds" quoted; fi
printf 'serve on port 8080\n\nwhen someone GETs /sum\n  remember "0.1" as a\n  calculate the a plus 1 as r\n  reply with the r\n' > $W/accepted.neno
if build accepted && [ -x $W/accepted ] && ! grep -q 'reserved word' $W/accepted.log; then ok "a reserved word the model reads still builds"; else bad "a reserved word the model reads still builds" accepted; fi
rm -rf "$W"; exit $fail
