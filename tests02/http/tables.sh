#!/bin/bash
source "$(dirname "$0")/lib.sh"

rc=$(build "$REPO/examples/static-routes.neno" static)
check sbuild "$rc" 0
if [ "$rc" = 0 ]; then
  start static 18101
  check sroot "$(code http://127.0.0.1:18101/)" 200
  check srootbody "$(body http://127.0.0.1:18101/)" "Welcome"
  check sabout "$(body http://127.0.0.1:18101/about)" "About us"
  check snone "$(code http://127.0.0.1:18101/missing)" 404
  check smethod "$(code http://127.0.0.1:18101/ping)" 405
  check sallow "$(header Allow -X GET http://127.0.0.1:18101/ping)" POST
  R=$(curl -s -D "$WORK/static-ping.headers" -o "$WORK/static-ping.body" -m 5 -w '%{http_code}' -X POST http://127.0.0.1:18101/ping)
  check spingcode "$R" 201
  check spingbody "$(cat "$WORK/static-ping.body")" pong
  PINGHEADER=$(tr -d '\r' < "$WORK/static-ping.headers" | grep -i '^X-Reply:' | head -1 | sed 's/^[^:]*: *//')
  check spingheader "$PINGHEADER" pong
  R=$(curl -s -m 5 -w '\n%{http_code}' -X DELETE http://127.0.0.1:18101/session)
  STATUS=${R##*$'\n'}
  RESP=${R%$'\n'*}
  check sdeletecode "$STATUS" 204
  check sdeletebody "$RESP" ""
  check sgone "$(code http://127.0.0.1:18101/gone)" 410
  stop static
fi

rc=$(build "$REPO/examples/validation.neno" validation)
check vbuild "$rc" 0
if [ "$rc" = 0 ]; then
  start validation 18102
  check vmissingcode "$(code http://127.0.0.1:18102/hello)" 400
  check vmissingbody "$(body http://127.0.0.1:18102/hello)" "who are you?"
  check vname "$(body 'http://127.0.0.1:18102/hello?name=Ada')" Ada
  R=$(curl -s -m 5 -w '\n%{http_code}' -X POST http://127.0.0.1:18102/signup -H 'Content-Type: application/json' -d '{"name":"Ada"}')
  STATUS=${R##*$'\n'}
  RESP=${R%$'\n'*}
  check vmissingfieldcode "$STATUS" 400
  check vmissingfieldbody "$RESP" "missing field: email"
  R=$(curl -s -m 5 -w '\n%{http_code}' -X POST http://127.0.0.1:18102/signup -H 'Content-Type: application/json' -d '{"name":"","email":"ada@example.com"}')
  STATUS=${R##*$'\n'}
  RESP=${R%$'\n'*}
  check vemptycode "$STATUS" 400
  check vemptybody "$RESP" "name is empty"
  R=$(curl -s -m 5 -w '\n%{http_code}' -X POST http://127.0.0.1:18102/signup -H 'Content-Type: application/json' -d '{"name":"Ada","email":"ada@example.com","age":17}')
  STATUS=${R##*$'\n'}
  RESP=${R%$'\n'*}
  check vyoungcode "$STATUS" 400
  check vyoungbody "$RESP" "too young"
  R=$(curl -s -m 5 -w '\n%{http_code}' -X POST http://127.0.0.1:18102/signup -H 'Content-Type: application/json' -d '{"name":"Ada","email":"ada@example.com","age":18}')
  STATUS=${R##*$'\n'}
  RESP=${R%$'\n'*}
  check vokcode "$STATUS" 201
  check vokbody "$RESP" welcome
  stop validation
fi

rc=$(build "$REPO/examples/auth.neno" auth)
check abuild "$rc" 0
if [ "$rc" = 0 ]; then
  start auth 18103
  check arootcode "$(code http://127.0.0.1:18103/)" 200
  check arootbody "$(body http://127.0.0.1:18103/)" "public page"
  check aguardcode "$(code http://127.0.0.1:18103/secret)" 401
  check aguardbody "$(body http://127.0.0.1:18103/secret)" "please log in"
  check asecret "$(body -H 'Authorization: Bearer letmein' http://127.0.0.1:18103/secret)" "the secret is 42"
  check aprefix "$(code http://127.0.0.1:18103/secretive)" 404
  stop auth
fi

rc=$(build "$REPO/examples/crud.neno" crud)
check cbuild "$rc" 0
if [ "$rc" = 0 ]; then
  start crud 18104
  check clistempty "$(body http://127.0.0.1:18104/users)" "[]"
  R=$(curl -s -m 5 -w '\n%{http_code}' -X POST http://127.0.0.1:18104/users -H 'Content-Type: application/json' -d '{"name":"Ada","email":"a@example.com"}')
  STATUS=${R##*$'\n'}
  RESP=${R%$'\n'*}
  check ccreatecode "$STATUS" 201
  check ccreatebody "$RESP" '{"id":1,"name":"Ada","email":"a@example.com"}'
  check citem "$(body http://127.0.0.1:18104/users/1)" '{"id":1,"name":"Ada","email":"a@example.com"}'
  check cmissing "$(code http://127.0.0.1:18104/users/2)" 404
  R=$(curl -s -m 5 -w '\n%{http_code}' -X PUT http://127.0.0.1:18104/users/1 -H 'Content-Type: application/json' -d '{"name":"Grace"}')
  STATUS=${R##*$'\n'}
  RESP=${R%$'\n'*}
  check cupdatecode "$STATUS" 200
  check cupdatebody "$RESP" '{"id":1,"name":"Grace","email":"a@example.com"}'
  check clist "$(body http://127.0.0.1:18104/users)" '[{"id":1,"name":"Grace","email":"a@example.com"}]'
  R=$(curl -s -m 5 -w '\n%{http_code}' -X DELETE http://127.0.0.1:18104/users/1)
  STATUS=${R##*$'\n'}
  RESP=${R%$'\n'*}
  check cdeletecode "$STATUS" 204
  check cdeletebody "$RESP" ""
  check cdeleted "$(code http://127.0.0.1:18104/users/1)" 404
  stop crud
fi

finish
