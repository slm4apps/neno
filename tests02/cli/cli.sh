#!/bin/bash
source "$(dirname "$0")/../http/lib.sh"

has() { grep -q -- "$2" "$1" && echo yes || echo no; }

"$NENO" --version >"$WORK/version.log" 2>&1
check ver-exit "$?" 0
IFS= read -r first <"$WORK/version.log"
case "$first" in
  "neno 0.2"*) check ver-line yes yes ;;
  *) check ver-line "$first" "neno 0.2..." ;;
esac

"$NENO" help >"$WORK/help.log" 2>&1
check help-exit "$?" 0
check help-text "$(has "$WORK/help.log" 'neno build')" yes

"$NENO" unknown-command >"$WORK/unknown.log" 2>&1
check unknown-exit "$?" 2

cat >"$WORK/hello.neno" <<'EOF'
serve on port 8080

when someone GETs /
  reply with "Welcome"
EOF

"$NENO" build "$WORK/hello.neno" --model "$WORK/missing.nmw" -o "$WORK/missing" >"$WORK/missing.out" 2>"$WORK/missing.err"
check missing-exit "$?" 2
IFS= read -r first <"$WORK/missing.err"
case "$first" in
  neno:*) check missing-prefix yes yes ;;
  *) check missing-prefix "$first" "neno:..." ;;
esac

cat >"$WORK/comments.neno" <<'EOF'
# Only comments.
# Nothing to compile.
EOF
"$NENO" build "$WORK/comments.neno" --model "$MODEL" -o "$WORK/comments" >"$WORK/comments.log" 2>&1
check comments-exit "$?" 2
check comments-text "$(has "$WORK/comments.log" 'nothing to build')" yes

cat >"$WORK/indent.neno" <<'EOF'
serve on port 8080
when someone GETs /
   reply with "Welcome"
EOF
"$NENO" build "$WORK/indent.neno" --model "$MODEL" -o "$WORK/indent" >"$WORK/indent.log" 2>&1
check indent-exit "$?" 2
check indent-text "$(has "$WORK/indent.log" 'did you mean 2 or 4')" yes

cat >"$WORK/text.nmw" <<'EOF'
This is a text file, not a model.
EOF
"$NENO" build "$WORK/hello.neno" --model "$WORK/text.nmw" -o "$WORK/text-model" >"$WORK/text-model.log" 2>&1
check model-exit "$?" 2
check model-text "$(has "$WORK/text-model.log" 'not a Neno model file')" yes

rc=$(build "$WORK/hello.neno" hello)
check hello-exit "$rc" 0
if [ "$rc" = 0 ]; then
  check hello-built "$(has "$WORK/hello.build.log" 'built')" yes

  rc=$(build "$WORK/hello.neno" hello-again)
  check repeat-exit "$rc" 0
  if [ "$rc" = 0 ]; then
    check repeat-cache "$(has "$WORK/hello-again.build.log" 'cached')" yes
    cmp -s "$WORK/hello" "$WORK/hello-again"
    check repeat-bytes "$?" 0
  fi

  "$NENO" build "$WORK/hello.neno" --model "$MODEL" --plugins "$REPO/plugins02" --explain -o "$WORK/explained" >"$WORK/explain.log" 2>&1
  rc=$?
  check explain-exit "$rc" 0
  if [ "$rc" = 0 ]; then
    check explain-text "$(has "$WORK/explain.log" 'confidence\|%')" yes
  fi
fi

cat >"$WORK/bad-path.neno" <<'EOF'
serve on port 8080

when someone GETs x
  reply with "Welcome"
EOF
"$NENO" build "$WORK/bad-path.neno" --model "$MODEL" -o "$WORK/bad-path" >"$WORK/bad-path.log" 2>&1
check path-exit "$?" 1
check path-text "$(has "$WORK/bad-path.log" 'not sure I read this line right')" yes
if [ -e "$WORK/bad-path" ]; then
  check path-output yes no
else
  check path-output no no
fi

"$NENO" info "$MODEL" >"$WORK/info.log" 2>&1
check info-exit "$?" 0
check info-context "$(has "$WORK/info.log" 'ctx=16384')" yes

mkdir "$WORK/empty" "$WORK/tdir"
(cd "$WORK/empty" && "$NENO" test --model "$MODEL") >"$WORK/empty.log" 2>&1
check empty-exit "$?" 1
check empty-text "$(has "$WORK/empty.log" 'no test files')" yes

cat >"$WORK/tdir/plain.test.neno" <<'EOF'
when the program starts
  log "hello"
EOF
(cd "$WORK/tdir" && "$NENO" test plain.test.neno --model "$MODEL" --plugins "$REPO/plugins02" --time 60) >"$WORK/plain-test.log" 2>&1
check plain-exit "$?" 1
check plain-text "$(has "$WORK/plain-test.log" 'no checks')" yes

case "$OSTYPE" in
  linux*)
    cat >"$WORK/tdir/pass.test.neno" <<'EOF'
use the test plugin

when the program starts
  do "test.same" with "two", 2 and 2 as x
  do "test.done" as x
EOF
    cat >"$WORK/tdir/fail.test.neno" <<'EOF'
use the test plugin

when the program starts
  do "test.same" with "two", 1 and 2 as x
  do "test.done" as x
EOF

    (cd "$WORK/tdir" && "$NENO" test pass.test.neno --model "$MODEL" --plugins "$REPO/plugins02" --time 60) >"$WORK/pass-test.log" 2>&1
    check pass-exit "$?" 0

    (cd "$WORK/tdir" && "$NENO" test fail.test.neno --model "$MODEL" --plugins "$REPO/plugins02" --time 60) >"$WORK/fail-test.log" 2>&1
    check fail-exit "$?" 1
    check fail-got "$(has "$WORK/fail-test.log" 'got 1')" yes
    check fail-want "$(has "$WORK/fail-test.log" 'want 2')" yes
    ;;
esac

finish
