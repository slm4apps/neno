#!/bin/bash
source "$(dirname "$0")/lib.sh"

bighead=$(head -c 17000 /dev/zero | tr '\0' a)
longurl=$(head -c 2050 /dev/zero | tr '\0' a)
head -c 1100000 /dev/zero | tr '\0' a > "$WORK/big.txt"

built=$(build "$REPO/examples/static-routes.neno" routes)
check routes-build "$built" 0
if [ "$built" == 0 ]; then
  start routes 18080
  check limit-413 "$(code -X POST --data-binary @"$WORK/big.txt" http://127.0.0.1:18080/ping)" 413
  check limit-414 "$(code "http://127.0.0.1:18080/?$longurl")" 414
  check limit-431 "$(code -H "X-Big: $bighead" http://127.0.0.1:18080/)" 431
  check limit-400 "$(code -X POST -H 'Content-Length: 1' -H 'Content-Length: 1' --data-binary x http://127.0.0.1:18080/ping)" 400
  check limit-501 "$(code -X POST -H 'Transfer-Encoding: chunked' --data-binary x http://127.0.0.1:18080/ping)" 501
  stop routes
fi

built=$(build "$REPO/examples/todo-ui/todo.neno" app)
check app-build "$built" 0
if [ "$built" == 0 ]; then
  start app 18081
  check app-root "$(code http://127.0.0.1:18081/)" 200
  check app-index "$(body http://127.0.0.1:18081/)" "$(cat "$REPO/examples/todo-ui/public/index.html")"
  stop app
fi

finish
