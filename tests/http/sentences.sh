#!/bin/bash
source "$(dirname "$0")/lib.sh"

b=$(build "$REPO/examples/shortener-ui/shortener.neno" shortener --yes)
check short-build "$b" 0
if [ "$b" = 0 ]; then
  start shortener 18231 NENO_SECRET=sentences-test-secret

  r=$(curl -s -m 5 -w '\n%{http_code}' -H 'Content-Type: application/json' \
    -d '{"url":"http://example.org/x"}' http://127.0.0.1:18231/api/links)
  check link-add "${r##*$'\n'}" 201
  json=${r%$'\n'*}
  link=$(printf '%s\n' "$json" | grep -o '"code"[[:space:]]*:[[:space:]]*"[^"]*"' | sed 's/^[^:]*:[[:space:]]*"//; s/"$//')
  check code-length "${#link}" 6
  valid=0
  if [[ "$link" =~ ^[A-Za-z0-9]{6}$ ]]; then valid=1; fi
  check code-chars "$valid" 1

  r=$(curl -s -m 5 -w '\n%{http_code}' -H 'Content-Type: application/json' \
    -d '{"url":"ftp://example.org/x"}' http://127.0.0.1:18231/api/links)
  check link-invalid "${r##*$'\n'}" 422
  check link-error "${r%$'\n'*}" '{"errors":{"url":["must start with http"]}}'

  h=$(curl -s -m 5 -D - -o /dev/null "http://127.0.0.1:18231/go/$link")
  status=$(printf '%s\n' "$h" | sed -n '1s/^[^ ]* \([0-9][0-9][0-9]\).*/\1/p')
  location=$(printf '%s\n' "$h" | sed -n 's/^[Ll][Oo][Cc][Aa][Tt][Ii][Oo][Nn]:[[:space:]]*//p' | sed 's/\r$//')
  check go-status "$status" 302
  check go-location "$location" http://example.org/x
  json=$(body http://127.0.0.1:18231/api/links)
  hits=$(printf '%s\n' "$json" | grep -o '"hits"[[:space:]]*:[[:space:]]*[0-9]*' | sed 's/^[^:]*:[[:space:]]*//')
  check hits-one "$hits" 1

  h=$(curl -s -m 5 -D - -o /dev/null "http://127.0.0.1:18231/go/$link")
  status=$(printf '%s\n' "$h" | sed -n '1s/^[^ ]* \([0-9][0-9][0-9]\).*/\1/p')
  check go-again "$status" 302
  json=$(body http://127.0.0.1:18231/api/links)
  hits=$(printf '%s\n' "$json" | grep -o '"hits"[[:space:]]*:[[:space:]]*[0-9]*' | sed 's/^[^:]*:[[:space:]]*//')
  check hits-two "$hits" 2

  r=$(curl -s -m 5 -w '\n%{http_code}' http://127.0.0.1:18231/go/nosuch)
  check go-missing "${r##*$'\n'}" 404
  check go-message "${r%$'\n'*}" 'no such link'
  stop shortener
fi

b=$(build "$REPO/examples/petstore-ui/petstore.neno" petstore --yes)
check pets-build "$b" 0
if [ "$b" = 0 ]; then
  start petstore 18232 NENO_SECRET=sentences-test-secret

  for status in available sold pending; do
    r=$(curl -s -m 5 -w '\n%{http_code}' -H 'Content-Type: application/json' \
      -d "{\"name\":\"$status-pet\",\"status\":\"$status\",\"price\":5}" \
      http://127.0.0.1:18232/api/pets)
    check "pet-$status" "${r##*$'\n'}" 201
  done

  check sold-status "$(code 'http://127.0.0.1:18232/api/pets?status=sold')" 200
  json=$(body 'http://127.0.0.1:18232/api/pets?status=sold')
  count=$(printf '%s\n' "$json" | grep -o '"id"[[:space:]]*:' | grep -c .)
  check sold-count "$count" 1
  name=$(printf '%s\n' "$json" | grep -o '"name"[[:space:]]*:[[:space:]]*"[^"]*"' | sed 's/^[^:]*:[[:space:]]*"//; s/"$//')
  check sold-name "$name" sold-pet
  value=$(printf '%s\n' "$json" | grep -o '"status"[[:space:]]*:[[:space:]]*"[^"]*"' | sed 's/^[^:]*:[[:space:]]*"//; s/"$//')
  check sold-value "$value" sold

  r=$(curl -s -m 5 -w '\n%{http_code}' -H 'Content-Type: application/json' \
    -d '{"name":"bad-pet","status":"bogus"}' http://127.0.0.1:18232/api/pets)
  check pet-invalid "${r##*$'\n'}" 422
  check pet-error "${r%$'\n'*}" '{"errors":{"status":["must be available, pending or sold"]}}'

  check pets-status "$(code http://127.0.0.1:18232/api/pets)" 200
  json=$(body http://127.0.0.1:18232/api/pets)
  count=$(printf '%s\n' "$json" | grep -o '"id"[[:space:]]*:' | grep -c .)
  check pets-count "$count" 3
  for status in available sold pending; do
    count=$(printf '%s\n' "$json" | grep -o "\"name\"[[:space:]]*:[[:space:]]*\"$status-pet\"" | grep -c .)
    check "list-$status" "$count" 1
  done

  # This source has no price-comparison route.
  stop petstore
fi

b=$(build "$REPO/examples/conduit-ui/conduit.neno" conduit --yes)
check blog-build "$b" 0
if [ "$b" = 0 ]; then
  start conduit 18233 NENO_SECRET=sentences-test-secret

  r=$(curl -s -m 5 -w '\n%{http_code}' -H 'Content-Type: application/json' \
    -d '{"username":"ann","email":"a@b.c"}' http://127.0.0.1:18233/api/users)
  check user-add "${r##*$'\n'}" 201
  json=${r%$'\n'*}
  wrapped=0
  case "$json" in '{"user":{'*) wrapped=1 ;; esac
  check user-wrap "$wrapped" 1

  r=$(curl -s -m 5 -w '\n%{http_code}' -H 'Content-Type: application/json' \
    -d '{"email":"a@b.c","password":"sentence-password"}' \
    http://127.0.0.1:18233/api/credentials)
  check cred-add "${r##*$'\n'}" 201

  r=$(curl -s -m 5 -w '\n%{http_code}' -H 'Content-Type: application/json' \
    -d '{"email":"a@b.c","password":"sentence-password"}' \
    http://127.0.0.1:18233/api/users/login)
  check login-status "${r##*$'\n'}" 200
  token=${r%$'\n'*}

  for ((i=1; i<=12; i++)); do
    r=$(curl -s -m 5 -w '\n%{http_code}' \
      -H 'Content-Type: application/json' -H "Authorization: Bearer $token" \
      -d "{\"title\":\"Article $i\",\"description\":\"A description\",\"text\":\"Article text\"}" \
      http://127.0.0.1:18233/api/articles)
    check "article-$i" "${r##*$'\n'}" 201
    if [ "$i" = 1 ]; then
      json=${r%$'\n'*}
      slug=$(printf '%s\n' "$json" | grep -o '"slug"[[:space:]]*:[[:space:]]*"[^"]*"' | sed 's/^[^:]*:[[:space:]]*"//; s/"$//')
      valid=0
      if [[ "$slug" =~ ^[a-z0-9]+(-[a-z0-9]+)+$ ]]; then valid=1; fi
      check slug-shape "$valid" 1
    fi
  done

  check page-one-code "$(code 'http://127.0.0.1:18233/api/articles?page=1')" 200
  json=$(body 'http://127.0.0.1:18233/api/articles?page=1')
  count=$(printf '%s\n' "$json" | grep -o '"id"[[:space:]]*:' | grep -c .)
  check page-one-size "$count" 10
  newest=$(printf '%s\n' "$json" | grep -o '"title"[[:space:]]*:[[:space:]]*"[^"]*"' | sed -n '1p' | sed 's/^[^:]*:[[:space:]]*"//; s/"$//')
  check newest-first "$newest" 'Article 12'

  check page-two-code "$(code 'http://127.0.0.1:18233/api/articles?page=2')" 200
  json=$(body 'http://127.0.0.1:18233/api/articles?page=2')
  count=$(printf '%s\n' "$json" | grep -o '"id"[[:space:]]*:' | grep -c .)
  check page-two-size "$count" 2

  check cors-origin "$(header Access-Control-Allow-Origin -H 'Origin: http://x.test' http://127.0.0.1:18233/api/articles)" '*'

  # These sources have no route using a "whose ... contains" filter.
  stop conduit
fi

finish
