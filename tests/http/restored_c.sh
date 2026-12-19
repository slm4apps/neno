#!/bin/bash
source "$(dirname "$0")/lib.sh"

unset NENO_MAX_PASSWORD NENO_MAX_ROWS NENO_STATIC_MAX_AGE NENO_MAX_BUFFER

# 7. Password length limit.
rc=$(build "$REPO/examples/notes-ui/notes.neno" notes --yes)
check pw_build "$rc" 0
if [ "$rc" -eq 0 ]; then
  start notes 18211 NENO_MAX_PASSWORD=8
  check pw_long_code "$(code -X POST http://127.0.0.1:18211/api/signup -H 'Content-Type: application/json' -d '{"email":"a@example.com","password":"123456789"}')" 422
  got=$(body -X POST http://127.0.0.1:18211/api/signup -H 'Content-Type: application/json' -d '{"email":"a@example.com","password":"123456789"}' | grep -o 'too long' | wc -l | tr -d '[:space:]')
  check pw_long_body "$got" 1
  check pw_short_code "$(code -X POST http://127.0.0.1:18211/api/signup -H 'Content-Type: application/json' -d '{"email":"a@example.com","password":"12345678"}')" 201
  check pw_login_code "$(code -X POST http://127.0.0.1:18211/api/login -H 'Content-Type: application/json' -d '{"email":"a@example.com","password":"123456789"}')" 401
  stop notes
fi

# 8. Maximum rows returned by find all.
rc=$(build "$REPO/examples/crud.neno" crud --yes)
check rows_build "$rc" 0
if [ "$rc" -eq 0 ]; then
  rm -f "$WORK/crud.db"
  start crud 18212 NENO_MAX_ROWS=3
  for i in 1 2 3 4 5; do
    curl -s -o /dev/null -X POST http://127.0.0.1:18212/users -H 'Content-Type: application/json' -d "{\"name\":\"User$i\",\"email\":\"user$i@example.com\"}"
  done
  got=$(body http://127.0.0.1:18212/users | grep -o '"id":' | wc -l | tr -d '[:space:]')
  check rows_capped "$got" 3
  stop crud

  start crud 18212
  got=$(body http://127.0.0.1:18212/users | grep -o '"id":' | wc -l | tr -d '[:space:]')
  check rows_default "$got" 5
  stop crud
fi

# 9. Static file cache age.
mkdir -p "$WORK/app/public"
cat > "$WORK/app/app.neno" <<'NENO'
serve on port 8080

serve the files in "public"
NENO
printf '<h1>hi</h1>\n' > "$WORK/app/public/index.html"
rc=$(build "$WORK/app/app.neno" static --yes)
check static_build "$rc" 0
if [ "$rc" -eq 0 ]; then
  start static 18213
  check static_default "$(header Cache-Control http://127.0.0.1:18213/)" no-cache
  stop static

  start static 18213 NENO_STATIC_MAX_AGE=600
  check static_age "$(header Cache-Control http://127.0.0.1:18213/)" 'public, max-age=600'
  stop static

  start static 18213 NENO_STATIC_MAX_AGE=0
  check static_zero "$(header Cache-Control http://127.0.0.1:18213/)" no-cache
  stop static

  start static 18213 NENO_STATIC_MAX_AGE=abc
  check static_invalid "$(header Cache-Control http://127.0.0.1:18213/)" no-cache
  stop static
fi

# 11. Maximum buffer size for file reads.
cat > "$WORK/buffer.neno" <<'NENO'
serve on port 8080

when someone GETs /size
  read the bytes of the file "big.bin" as data
  remember the length of the data as n
  reply with the n
NENO
printf '%0100d' 0 > "$WORK/big.bin"
rc=$(build "$WORK/buffer.neno" buffer --yes)
check buffer_build "$rc" 0
if [ "$rc" -eq 0 ]; then
  start buffer 18214 NENO_MAX_BUFFER=50
  got=$(body http://127.0.0.1:18214/size)
  if [ "$got" = 100 ]; then got=yes; else got=no; fi
  check buffer_capped "$got" no
  stop buffer

  start buffer 18214
  check buffer_default "$(body http://127.0.0.1:18214/size)" 100
  stop buffer
fi

finish
