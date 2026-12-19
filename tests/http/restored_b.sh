#!/bin/bash
source "$(dirname "$0")/lib.sh"

SRC="$REPO/examples/static-routes.neno"

b=$(build "$SRC" busy --yes)
check build4 "$b" 0
if [ "$b" -eq 0 ]; then
  start busy 18215
  (cd "$WORK" && timeout 10 env NENO_HOST=127.0.0.1 NENO_PORT=18215 NENO_DB="$WORK/busy-second.db" NENO_SECRET=testsecret-0123456789abcdef ./busy >"$WORK/busy-second.out" 2>"$WORK/busy-second.err")
  rc=$?
  check busyexit "$rc" 71
  busyerr=$(<"$WORK/busy-second.err")
  case "$busyerr" in *"could not listen on port 18215"*) got=yes;; *) got=no;; esac
  check busymsg "$got" yes
  stop busy
fi

cat >"$WORK/log.neno" <<'NENO'
serve on port 8080

when someone GETs /
  reply with "Welcome"
NENO
b=$(build "$WORK/log.neno" logbin --yes)
check build5 "$b" 0
if [ "$b" -eq 0 ]; then
  cat >"$WORK/logwrap" <<'SH'
#!/bin/bash
exec ./logbin --log
SH
  chmod +x "$WORK/logwrap"
  start logwrap 18216
  code http://127.0.0.1:18216/ >/dev/null
  code http://127.0.0.1:18216/nothing >/dev/null
  stop logwrap
  logged=$(<"$WORK/logwrap.log")
  case "$logged" in *"GET / -> 200"*) got=yes;; *) got=no;; esac
  check logroot "$got" yes
  case "$logged" in *"GET / -> 200"*route\ /*) got=yes;; *) got=no;; esac
  check logroute "$got" yes
  case "$logged" in *"GET /nothing -> 404"*) got=yes;; *) got=no;; esac
  check logmiss "$got" yes
  case "$logged" in *"GET /nothing -> 404"*"(none)"*) got=yes;; *) got=no;; esac
  check lognone "$got" yes

  start logbin 18216
  code http://127.0.0.1:18216/ >/dev/null
  code http://127.0.0.1:18216/nothing >/dev/null
  stop logbin
  normal=$(<"$WORK/logbin.log")
  case "$normal" in *"->"*) got=yes;; *) got=no;; esac
  check nolog "$got" no

  NENO_HOST=127.0.0.1 NENO_PORT=18217 NENO_DB="$WORK/run-log.db" NENO_SECRET=testsecret-0123456789abcdef \
    "$NENO" run "$WORK/log.neno" --log --time 8 --model "$MODEL" --yes >"$WORK/run-log.out" 2>&1 &
  runpid=$!
  PID=$runpid
  for i in $(seq 1 100); do
    if curl -s -o /dev/null -m 1 http://127.0.0.1:18217/; then break; fi
    sleep 0.2
  done
  code http://127.0.0.1:18217/ >/dev/null
  code http://127.0.0.1:18217/nothing >/dev/null
  wait "$runpid"
  PID=""
  runlog=$(<"$WORK/run-log.out")
  case "$runlog" in *"GET / -> 200"*) got=yes;; *) got=no;; esac
  check runlogroot "$got" yes
  case "$runlog" in *"GET /nothing -> 404"*) got=yes;; *) got=no;; esac
  check runlogmiss "$got" yes
fi

b=$(build "$SRC" secret --yes)
check build6 "$b" 0
if [ "$b" -eq 0 ]; then
  (cd "$WORK" && timeout 5 env NENO_HOST=127.0.0.1 NENO_PORT=18218 NENO_DB="$WORK/short-secret.db" NENO_SECRET=short ./secret >"$WORK/short-secret.out" 2>"$WORK/short-secret.err")
  rc=$?
  check secretexit "$rc" 77
  shortmsg=$(<"$WORK/short-secret.err")
  shortmsg=${shortmsg,,}
  case "$shortmsg" in *secret*) got=yes;; *) got=no;; esac
  check secretmsg "$got" yes

  start secret 18219 NENO_SECRET=0123456789abcdef
  check secret16 "$(code http://127.0.0.1:18219/)" 200
  stop secret

  start secret 18220 NENO_SECRET=shrt NENO_MIN_SECRET=4
  check secretmin "$(code http://127.0.0.1:18220/)" 200
  stop secret

  longsecret=$(printf '%065d' 0)
  cat >"$WORK/longwrap" <<EOF
#!/bin/bash
exec ./secret 2>"$WORK/long-secret.err"
EOF
  chmod +x "$WORK/longwrap"
  start longwrap 18224 NENO_SECRET="$longsecret"
  check secretlong "$(code http://127.0.0.1:18224/)" 200
  longmsg=$(<"$WORK/long-secret.err")
  longmsg=${longmsg,,}
  case "$longmsg" in *secret*) got=yes;; *) got=no;; esac
  check secretwarn "$got" yes
  stop longwrap
fi

b=$(build "$SRC" backlog --yes)
check build10 "$b" 0
if [ "$b" -eq 0 ]; then
  start backlog 18225 NENO_BACKLOG=1
  check backlog1 "$(code http://127.0.0.1:18225/)" 200
  stop backlog

  start backlog 18226 NENO_BACKLOG=4096
  check backlog4096 "$(code http://127.0.0.1:18226/)" 200
  stop backlog

  start backlog 18227 NENO_BACKLOG=abc
  check backlogbad "$(code http://127.0.0.1:18227/)" 200
  stop backlog
fi

finish
