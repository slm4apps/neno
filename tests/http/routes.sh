#!/bin/bash
source "$(dirname "$0")/lib.sh"

r=$(build "$REPO/examples/static-routes.neno" stat --yes)
check s_bld "$r" 0
if [ "$r" -eq 0 ]; then
  start stat 18081
  check s_root "$(body http://127.0.0.1:18081/)" "Welcome"
  check s_about "$(body http://127.0.0.1:18081/about)" "About us"
  check s_ping_code "$(code -X POST http://127.0.0.1:18081/ping)" 201
  check s_ping_body "$(body -X POST http://127.0.0.1:18081/ping)" "pong"
  check s_ping_head "$(header X-Reply -X POST http://127.0.0.1:18081/ping)" "pong"
  check s_session "$(code -X DELETE http://127.0.0.1:18081/session)" 204
  check s_gone "$(code http://127.0.0.1:18081/gone)" 410
  check s_missing "$(code http://127.0.0.1:18081/no-route)" 404
  stop stat
fi

r=$(build "$REPO/examples/validation.neno" valid --yes)
check v_bld "$r" 0
if [ "$r" -eq 0 ]; then
  start valid 18082
  check v_no_name_code "$(code http://127.0.0.1:18082/hello)" 400
  check v_no_name_body "$(body http://127.0.0.1:18082/hello)" "who are you?"
  check v_name "$(body 'http://127.0.0.1:18082/hello?name=Ada')" "Ada"
  check v_missing_email_code "$(code -X POST -H 'Content-Type: application/json' -d '{"name":"Ada"}' http://127.0.0.1:18082/signup)" 400
  check v_missing_email_body "$(body -X POST -H 'Content-Type: application/json' -d '{"name":"Ada"}' http://127.0.0.1:18082/signup)" "missing field: email"
  check v_empty_name "$(body -X POST -H 'Content-Type: application/json' -d '{"name":"","email":"ada@example.com","age":20}' http://127.0.0.1:18082/signup)" "name is empty"
  check v_young "$(body -X POST -H 'Content-Type: application/json' -d '{"name":"Ada","email":"ada@example.com","age":17}' http://127.0.0.1:18082/signup)" "too young"
  check v_signup_code "$(code -X POST -H 'Content-Type: application/json' -d '{"name":"Ada","email":"ada@example.com","age":18}' http://127.0.0.1:18082/signup)" 201
  check v_signup_body "$(body -X POST -H 'Content-Type: application/json' -d '{"name":"Ada","email":"ada@example.com","age":18}' http://127.0.0.1:18082/signup)" "welcome"
  stop valid
fi

r=$(build "$REPO/examples/auth.neno" auth --yes)
check a_bld "$r" 0
if [ "$r" -eq 0 ]; then
  start auth 18083
  check a_public "$(body http://127.0.0.1:18083/)" "public page"
  check a_secret_code "$(code http://127.0.0.1:18083/secret)" 401
  check a_secret_body "$(body http://127.0.0.1:18083/secret)" "please log in"
  check a_secret_ok "$(body -H 'Authorization: Bearer letmein' http://127.0.0.1:18083/secret)" "the secret is 42"
  check a_prefix_code "$(code http://127.0.0.1:18083/secret/x)" 401
  check a_prefix_ok "$(code -H 'Authorization: Bearer letmein' http://127.0.0.1:18083/secret/x)" 404
  check a_unmatched "$(code http://127.0.0.1:18083/secretive)" 404
  stop auth
fi

finish
