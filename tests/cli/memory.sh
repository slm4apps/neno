#!/bin/bash
# Memory cap, the one-line message of the error exit, and the reply area.
# usage: tests/cli/memory.sh NENO MODEL.nmw [PLUGINS_FOLDER]   (run from the repository root; builds for the machine it runs on; every job has a timeout; nothing here uses more than 1 GB)
NENO=$(cd $(dirname $1) && pwd)/$(basename $1); MODEL=$2; PLUGINS=${3:-$PWD/plugins}
case "$(uname -s)-$(uname -m)" in Darwin-arm64) T=macos-arm64;; Linux-aarch64) T=linux-arm64;; Linux-x86_64) T=linux-x86;; *) echo "no target for this machine"; exit 2;; esac
W=$(mktemp -d); export NENO_NO_UPDATE_CHECK=1 NENO_HOME=$W/home; mkdir -p $W/home; pass=0; fail=0
ok() { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1: wanted [$3] got [$2]"; fi; }
build() { perl -e 'alarm shift; exec @ARGV' 600 "$NENO" build $W/$1.neno -o $W/$1 --target $T --model "$MODEL" --plugins "$PLUGINS" --yes > $W/$1.build 2>&1 || { echo "build of $1 failed"; tail -5 $W/$1.build; exit 2; }; }
run() { perl -e 'alarm shift; exec @ARGV' 30 "$@" 2> $W/err; echo $?; }

# a program that takes 300 MiB, one megabyte at a time
cat > $W/grow.neno <<'NENO'
when the program starts
  remember 0 as i
  repeat while the i is less than 300
    make a buffer of 1048576 bytes as b
    put the byte 7 at 0 of b
    calculate the i plus 1 as i
  ask the system for call 94 with 0 as ended
NENO
# a program that writes past the end of a buffer
cat > $W/past.neno <<'NENO'
when the program starts
  make a buffer of 10 bytes as b
  put the byte 7 at 100 of b
  ask the system for call 94 with 0 as ended
NENO
build grow; build past
MM="neno: stopped: out of memory (the limit is NENO_MAX_MEMORY, ulimit -v or the machine)"
MB="neno: stopped: a buffer, list or reply is full (see docs/settings.md)"
ok "no cap: ends 0" "$(run $W/grow)" 0
ok "no cap: nothing on stderr" "$(cat $W/err)" ""
ok "2G cap: ends 0" "$(NENO_MAX_MEMORY=2G run $W/grow)" 0
ok "64M cap: exit 72" "$(NENO_MAX_MEMORY=64M run $W/grow)" 72
ok "64M cap: message" "$(cat $W/err)" "$MM"
ok "64m lower case" "$(NENO_MAX_MEMORY=64m run $W/grow)" 72
ok "64 MiB written in bytes" "$(NENO_MAX_MEMORY=67108864 run $W/grow)" 72
ok "1K (less than 1 MiB is raised to 1 MiB)" "$(NENO_MAX_MEMORY=1K run $W/grow)" 72
ok "1T cap: ends 0" "$(NENO_MAX_MEMORY=1T run $W/grow)" 0
ok "not a number: no cap" "$(NENO_MAX_MEMORY=lots run $W/grow)" 0
ok "0: no cap" "$(NENO_MAX_MEMORY=0 run $W/grow)" 0
ok "too big to be a size: no cap" "$(NENO_MAX_MEMORY=99999999999T run $W/grow)" 0
[ "$T" != macos-arm64 ] && ok "ulimit -v still works: exit 72" "$( (ulimit -v 200000 && run $W/grow) )" 72
ok "past the end: exit 73" "$(run $W/past)" 73
ok "past the end: message" "$(cat $W/err)" "$MB"
# a server whose reply is bigger than the reply area (4 MiB): a short 500, the server goes on (M3)
cat > $W/rep.neno <<'NENO'
serve on port 18151

when someone GETs /big
  remember "0123456789" as t
  for each i from 1 to 19
    join the t and the t as t
  reply with the t

when someone GETs /ok
  remember "0123456789" as t
  for each i from 1 to 16
    join the t and the t as t
  reply with the t
NENO
build rep
perl -e 'alarm shift; exec @ARGV' 60 $W/rep > $W/rep.log 2>&1 & RP=$!
sleep 2
get() { curl -s -m 15 -o $W/body -w "%{http_code} %{size_download}" http://127.0.0.1:18151$1; }
ok "reply under 4 MiB (655,360 bytes)" "$(get /ok)" "200 655360"
ok "reply over 4 MiB (5,242,880 bytes): 500" "$(get /big)" "500 22"
ok "the 500 says why" "$(cat $W/body)" "the reply is too large"
ok "the server answers the next request" "$(get /ok)" "200 655360"
ok "the server is still running" "$(kill -0 $RP 2>/dev/null && echo yes)" yes
kill $RP 2>/dev/null; wait $RP 2>/dev/null
rm -rf $W
echo "memory: $pass pass, $fail fail"
[ $fail = 0 ]
