#!/bin/bash
# A file read as bytes and replied with `reply with the data`: every byte is sent, zero bytes included.
source "$(dirname "$0")/lib.sh"

printf 'AB\0\0CD\0\0\0EF' > "$WORK/x.bin"            # 11 bytes with zeros
printf 'plain text, no zero bytes\n' > "$WORK/x.txt"

r=$(build "$REPO/tests/http/reply_bytes.neno" rbytes --yes)
check rb_bld "$r" 0
if [ "$r" -eq 0 ]; then
  start rbytes 18084
  check rb_bin_length "$(header Content-Length http://127.0.0.1:18084/bin)" 11
  body http://127.0.0.1:18084/bin -o "$WORK/got.bin" >/dev/null
  check rb_bin_same "$(cmp -s "$WORK/x.bin" "$WORK/got.bin" && echo same || echo differ)" same
  curl -s -m 5 -o "$WORK/got.txt" http://127.0.0.1:18084/txt
  check rb_txt_same "$(cmp -s "$WORK/x.txt" "$WORK/got.txt" && echo same || echo differ)" same
  check rb_json "$(body http://127.0.0.1:18084/json)" '"ok"'
  stop rbytes
fi

finish
