#!/bin/bash
source "$(dirname "$0")/lib.sh"

cat >"$WORK/remove.neno" <<'EOF'
serve on port 8080

there is a table notes with title

when someone POSTs /notes
  the body must have a title
  add it to notes
  reply 201 with the new note as JSON

when someone GETs /notes
  find all the notes in notes
  reply with the notes as JSON

when someone POSTs /clear
  remove everything from notes
  reply 204
EOF

rc=$(build "$WORK/remove.neno" remove --yes)
check remove_build "$rc" 0
if [ "$rc" = 0 ]; then
  start remove 18211
  check remove_add1 "$(code -X POST http://127.0.0.1:18211/notes -H 'Content-Type: application/json' -d '{"title":"one"}')" 201
  check remove_add2 "$(code -X POST http://127.0.0.1:18211/notes -H 'Content-Type: application/json' -d '{"title":"two"}')" 201
  check remove_list "$(body http://127.0.0.1:18211/notes)" '[{"id":1,"title":"one"},{"id":2,"title":"two"}]'
  check remove_clear "$(code -X POST http://127.0.0.1:18211/clear)" 204
  check remove_empty "$(body http://127.0.0.1:18211/notes)" '[]'
  check remove_add3 "$(code -X POST http://127.0.0.1:18211/notes -H 'Content-Type: application/json' -d '{"title":"three"}')" 201
  check remove_id3 "$(body http://127.0.0.1:18211/notes)" '[{"id":3,"title":"three"}]'
  stop remove
fi

cat >"$WORK/setting.neno" <<'EOF'
serve on port 8080

when someone GETs /home
  reply with the setting "MYVAL"

when someone GETs /unset
  reply with the setting "NOT_SET_ANYWHERE"
EOF

rc=$(build "$WORK/setting.neno" setting --yes)
check setting_build "$rc" 0
if [ "$rc" = 0 ]; then
  unset NOT_SET_ANYWHERE
  start setting 18212 MYVAL=hello42
  check setting_value "$(body http://127.0.0.1:18212/home)" hello42
  unset_code=$(code http://127.0.0.1:18212/unset)
  case "$unset_code" in
    200|500) unset_got="200 or 500" ;;
    *) unset_got=$unset_code ;;
  esac
  check setting_unset "$unset_got" "200 or 500"
  stop setting
fi

cat >"$WORK/arguments.neno" <<'EOF'
when the program starts
  write the argument 1 to the file "a1.txt"
  write the argument 2 to the file "a2.txt"
  remember "hello world" as payload
  write the first 5 bytes of the payload to the file "part.txt"
EOF

rc=$(build "$WORK/arguments.neno" arguments --yes)
check arguments_build "$rc" 0
if [ "$rc" = 0 ]; then
  (cd "$WORK" && env -u NENO_FILES timeout 10 ./arguments -- first second >arguments.run.log 2>&1)
  run_rc=$?
  check arguments_run "$run_rc" 0

  got=""
  if [ -f "$WORK/a1.txt" ]; then got=$(cat "$WORK/a1.txt"); fi
  check arguments_first "$got" first
  got=""
  if [ -f "$WORK/a2.txt" ]; then got=$(cat "$WORK/a2.txt"); fi
  check arguments_second "$got" second
  got=""
  if [ -f "$WORK/part.txt" ]; then got=$(cat "$WORK/part.txt"); fi
  check arguments_part "$got" hello

  rm -f "$WORK/a1.txt"
  (cd "$WORK" && env -u NENO_FILES timeout 10 ./arguments >arguments.missing.log 2>&1)
  missing_rc=$?
  if [ "$missing_rc" = 124 ]; then missing_got="timed out"; else missing_got="finished"; fi
  check arguments_missing_time "$missing_got" finished
  got=""
  if [ -f "$WORK/a1.txt" ]; then got=$(cat "$WORK/a1.txt"); fi
  check arguments_missing_file "$got" ""
fi

cat >"$WORK/longpart.neno" <<'EOF'
when the program starts
  remember "short" as payload
  write the first 50 bytes of the payload to the file "too-long.txt"
EOF

rc=$(build "$WORK/longpart.neno" longpart --yes)
check longpart_build "$rc" 0
if [ "$rc" = 0 ]; then
  (cd "$WORK" && env -u NENO_FILES ./longpart >longpart.log 2>&1)
  longpart_rc=$?
  check longpart_exit "$longpart_rc" 1
  if [ -s "$WORK/longpart.log" ]; then longpart_msg="present"; else longpart_msg="absent"; fi
  check longpart_message "$longpart_msg" present
fi

base=$(basename "$WORK")
rel_target="../${base}.escape"
abs_target="/tmp/${base}.absolute"

cat >"$WORK/relativepath.neno" <<EOF
when the program starts
  write "escape" to the file "$rel_target"
EOF

rc=$(build "$WORK/relativepath.neno" relativepath --yes)
check relativepath_build "$rc" 0
if [ "$rc" = 0 ]; then
  rm -f "/tmp/${base}.escape"
  (cd "$WORK" && env -u NENO_FILES ./relativepath >relativepath.log 2>&1)
  relative_rc=$?
  check relativepath_exit "$relative_rc" 1
  if [ -s "$WORK/relativepath.log" ]; then relative_msg="present"; else relative_msg="absent"; fi
  check relativepath_message "$relative_msg" present
  if [ -e "/tmp/${base}.escape" ]; then relative_file="present"; else relative_file="absent"; fi
  check relativepath_file "$relative_file" absent
  rm -f "/tmp/${base}.escape"
fi

cat >"$WORK/absolutepath.neno" <<EOF
when the program starts
  write "escape" to the file "$abs_target"
EOF

rc=$(build "$WORK/absolutepath.neno" absolutepath --yes)
check absolutepath_build "$rc" 0
if [ "$rc" = 0 ]; then
  rm -f "$abs_target"
  (cd "$WORK" && env -u NENO_FILES ./absolutepath >absolutepath.log 2>&1)
  absolute_rc=$?
  check absolutepath_exit "$absolute_rc" 1
  if [ -s "$WORK/absolutepath.log" ]; then absolute_msg="present"; else absolute_msg="absent"; fi
  check absolutepath_message "$absolute_msg" present
  if [ -e "$abs_target" ]; then absolute_file="present"; else absolute_file="absent"; fi
  check absolutepath_file "$absolute_file" absent
  rm -f "$abs_target"
fi

finish
