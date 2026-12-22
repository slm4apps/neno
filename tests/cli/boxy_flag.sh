#!/bin/bash
# `--boxy` of neno build and neno test without a terminal (tests/cli/boxy.py has the checks in a terminal).
# Without a terminal the command runs as if the word were not there: the same exit code, the same standard output,
# and the same standard error after one note line. The word may stand anywhere after the command.
# Needs: NENO (the neno binary); MODEL (a .nmw file) for the one build that succeeds. Run from the repository root.
# Every check prints `ok NAME` or `bad NAME` with `  got ...` and `  want ...`; the exit code is the number of bad checks.
NENO=${NENO:?set NENO}; MODEL=${MODEL:?set MODEL}
unset NENO_NO_UPDATE_CHECK
export NENO_UPDATE_CHECK=off
WORK=$(mktemp -d "${TMPDIR:-/tmp}/neno-boxyflag.XXXXXX") || exit 1
BAD=0
trap 'rm -rf "$WORK"' EXIT
export NENO_HOME="${NENO_HOME:-$WORK/home}" TMPDIR="$WORK"
NOTE="neno: --boxy needs a terminal; the command runs without the game"
check() { # NAME GOT WANT
  if [ "$2" == "$3" ]; then echo "ok $1"; else echo "bad $1"; echo "  got $2"; echo "  want $3"; BAD=$((BAD+1)); fi; }
same() { # NAME, then the command words; --boxy is added at the end (or where the words hold BOXY)
  local name=$1; shift
  local plain=() boxy=() w seen=0
  for w in "$@"; do
    if [ "$w" == BOXY ]; then boxy+=(--boxy); seen=1; else plain+=("$w"); boxy+=("$w"); fi
  done
  [ $seen == 1 ] || boxy+=(--boxy)
  "$NENO" "${plain[@]}" </dev/null >"$WORK/$name.plain.out" 2>"$WORK/$name.plain.err"; local want=$?
  "$NENO" "${boxy[@]}" </dev/null >"$WORK/$name.boxy.out" 2>"$WORK/$name.boxy.err"; local got=$?
  check "$name-exit" "$got" "$want"
  check "$name-stdout" "$(cmp -s "$WORK/$name.plain.out" "$WORK/$name.boxy.out" && echo same || echo differs)" same
  check "$name-note" "$(head -n 1 "$WORK/$name.boxy.err")" "$NOTE"
  check "$name-stderr" "$(tail -n +2 "$WORK/$name.boxy.err" | cmp -s "$WORK/$name.plain.err" - && echo same || echo differs)" same
}

"$NENO" help >"$WORK/help.log" 2>&1
check help-boxy "$(grep -c -- '--boxy' "$WORK/help.log")" 1

# a build that fails at once: the exit code and the words are those of the build without --boxy
same missing build "$WORK/nosuch.neno"
same middle build BOXY "$WORK/nosuch.neno" -o "$WORK/x"
same nomodel build "$WORK/nosuch.neno" --model "$WORK/missing.nmw"
same test test "$WORK/nosuch.neno"

# a build that succeeds: exit 0, the program is written, and nothing is left in TMPDIR
cat >"$WORK/hello.neno" <<'EOF'
serve on port 8080

when someone GETs /
  reply with "Welcome"
EOF
"$NENO" build "$WORK/hello.neno" --boxy --model "$MODEL" -o "$WORK/hello" </dev/null >"$WORK/ok.out" 2>"$WORK/ok.err"
check ok-exit "$?" 0
check ok-program "$([ -x "$WORK/hello" ] && echo yes || echo no)" yes
check ok-note "$(head -n 1 "$WORK/ok.err")" "$NOTE"
check ok-no-log "$(ls "$WORK" | grep -c '^neno-boxy-')" 0

echo neno.boxy_flag.done
exit $BAD
