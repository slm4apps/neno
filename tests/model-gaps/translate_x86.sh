#!/bin/bash
# Model gap (e): examples/tools/translate-x86.neno, built with the released model, crashes (trap, exit 133) on tools/tests/lang011/x86/unit2.arm
# and gives no out.x86, while unit1.arm is translated to the reference bytes. Expected to FAIL on unit2 until the 0.2.2 data is trained.
# Usage: NENO=bin/neno MODEL=neno.nmw PLUGINS=plugins REPO=<repo root> bash tests/model-gaps/translate_x86.sh      (Linux x86-64)
set -u
NENO=${NENO:-neno}; MODEL=${MODEL:?MODEL}; PLUGINS=${PLUGINS:-plugins}; REPO=${REPO:-.}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
cd "$W" || exit 2
"$NENO" build "$REPO/examples/tools/translate-x86.neno" --yes --model "$MODEL" --plugins "$PLUGINS" -o tx >build.log 2>&1 || { echo "FAIL build: $(tail -n 2 build.log)"; exit 1; }
bad=0
for u in unit1 unit2; do
  mkdir "$W/run-$u"; cp "$REPO/tools/tests/lang011/x86/$u.arm" "$W/run-$u/in.arm"   # fresh folder per unit: store.log is replayed on start
  ( cd "$W/run-$u" && "$W/tx" -- in.arm out.x86 >run.log 2>&1 ); rc=$?
  if [ "$rc" = 0 ] && cmp -s "$W/run-$u/out.x86" "$REPO/tools/tests/lang011/x86/$u.x86"; then echo "ok   $u: same bytes as the reference translator"
  else echo "FAIL $u: exit $rc, $( [ -f "$W/run-$u/out.x86" ] && echo 'wrong bytes' || echo 'no out.x86')"; bad=$((bad+1)); fi
done
echo "translate_x86: $((2-bad)) passed, $bad failed"; exit $((bad>0))
