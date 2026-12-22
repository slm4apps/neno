#!/bin/sh
# The route check of the shop: builds shop.neno, starts it on this machine only for at most 20 seconds, calls the routes
# with curl and compares the answers. Run it from any folder that has no plugins/ folder of its own, for example the parent:
#   sh shop/smoke.sh            (NENO names the neno program, default: neno)
set -u
here="$(cd "$(dirname "$0")" && pwd)"
neno="${NENO:-neno}"
work="$(mktemp -d)"
cp -R "$here"/. "$work"/
cd "$work/.." || exit 2
base="$(basename "$work")"
"$neno" build "$base/shop.neno" --yes -o "$base/shop" > "$base/build.log" 2>&1 || { tail -5 "$base/build.log"; exit 1; }
cd "$base" || exit 2
NENO_BIND=127.0.0.1 perl -e 'alarm 20; exec @ARGV' ./shop > /dev/null 2>&1 &
pid=$!
sleep 2
fail=0
check() { # NAME WANT GOT
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: want $2 got $3"; fail=1; fi
}
post() { curl -s -m 3 -o /dev/null -w '%{http_code}' -X POST -H 'content-type: application/json' -d "$2" "http://127.0.0.1:8180$1"; }
check "add a product" 201 "$(post /api/products '{"name":"Pen","price":"1.20","stock":"50"}')"
check "bad price" 422 "$(post /api/products '{"name":"Pen","price":"0","stock":"5"}')"
check "missing field" 400 "$(post /api/products '{"name":"Pen"}')"
check "list products" 200 "$(curl -s -m 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:8180/api/products)"
check "no such product" 404 "$(curl -s -m 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:8180/api/products/99)"
check "order" 201 "$(post /api/orders '{"product":"1","quantity":"3"}')"
check "order total" '"total":"3.60"' "$(curl -s -m 3 http://127.0.0.1:8180/api/orders | grep -o '"total":"[0-9.]*"' | head -1)"
check "bulk order is cheaper" 201 "$(post /api/orders '{"product":"1","quantity":"10"}')"
check "bulk total" '"total":"10.80"' "$(curl -s -m 3 http://127.0.0.1:8180/api/orders | grep -o '"total":"[0-9.]*"' | sed -n 2p)"
check "too many" 422 "$(post /api/orders '{"product":"1","quantity":"500"}')"
check "page" 200 "$(curl -s -m 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:8180/)"
kill "$pid" 2>/dev/null
rm -rf "$work"
exit "$fail"
