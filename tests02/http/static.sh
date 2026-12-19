#!/bin/bash
source "$(dirname "$0")/lib.sh"

mkdir -p "$WORK/sapp/public/sub"
cat >"$WORK/sapp/app.neno" <<'EOF'
serve on port 8080

serve the files in "public"

when someone GETs /api/ping
  reply with "pong"
EOF
printf %s '<h1>hello page</h1>' >"$WORK/sapp/public/index.html"
printf %s 'body{color:red}' >"$WORK/sapp/public/style.css"
printf %s 'var a=1;' >"$WORK/sapp/public/app.js"
printf %s '<p>sub</p>' >"$WORK/sapp/public/sub/page.html"
printf %s 'hidden' >"$WORK/sapp/public/.secret"
ln -s index.html "$WORK/sapp/public/link.html"

b=$(build "$WORK/sapp/app.neno" sbin --yes)
check b "$b" 0
[ "$b" = 0 ] || finish

start sbin 18241

check root-code "$(code http://127.0.0.1:18241/)" 200
check root-body "$(body http://127.0.0.1:18241/)" '<h1>hello page</h1>'
ct=$(header Content-Type http://127.0.0.1:18241/)
case "$ct" in *text/html*) got=yes ;; *) got=no ;; esac
check root-type "$got" yes
check root-length "$(header Content-Length http://127.0.0.1:18241/)" 19
check root-nosniff "$(header X-Content-Type-Options http://127.0.0.1:18241/)" nosniff
check root-cache "$(header Cache-Control http://127.0.0.1:18241/)" no-cache

check css-code "$(code http://127.0.0.1:18241/style.css)" 200
check css-body "$(body http://127.0.0.1:18241/style.css)" 'body{color:red}'
ct=$(header Content-Type http://127.0.0.1:18241/style.css)
case "$ct" in *text/css*) got=yes ;; *) got=no ;; esac
check css-type "$got" yes
check css-nosniff "$(header X-Content-Type-Options http://127.0.0.1:18241/style.css)" nosniff

check js-code "$(code http://127.0.0.1:18241/app.js)" 200
check js-body "$(body http://127.0.0.1:18241/app.js)" 'var a=1;'
ct=$(header Content-Type http://127.0.0.1:18241/app.js)
case "$ct" in *javascript*) got=yes ;; *) got=no ;; esac
check js-type "$got" yes
check js-nosniff "$(header X-Content-Type-Options http://127.0.0.1:18241/app.js)" nosniff

check sub-code "$(code http://127.0.0.1:18241/sub/page.html)" 200
check sub-body "$(body http://127.0.0.1:18241/sub/page.html)" '<p>sub</p>'
check sub-nosniff "$(header X-Content-Type-Options http://127.0.0.1:18241/sub/page.html)" nosniff

check hidden-code "$(code http://127.0.0.1:18241/.secret)" 404
if [ ! -e "$WORK/public/.secret" ] && [ ! -L "$WORK/public/.secret" ]; then got=yes; else got=no; fi
check hidden-copy "$got" yes

check link-code "$(code http://127.0.0.1:18241/link.html)" 404
if [ ! -e "$WORK/public/link.html" ] && [ ! -L "$WORK/public/link.html" ]; then got=yes; else got=no; fi
check link-copy "$got" yes

check missing-code "$(code http://127.0.0.1:18241/nothing.html)" 404

c=$(code --path-as-is http://127.0.0.1:18241/../app.neno)
case "$c" in 400|404) got=yes ;; *) got=no ;; esac
check escape-one "$got" yes
c=$(code --path-as-is http://127.0.0.1:18241/public/../../etc/passwd)
case "$c" in 400|404) got=yes ;; *) got=no ;; esac
check escape-two "$got" yes
c=$(code --path-as-is 'http://127.0.0.1:18241/%2e%2e/etc/passwd')
case "$c" in 400|404) got=yes ;; *) got=no ;; esac
check escape-three "$got" yes
c=$(code --path-as-is http://127.0.0.1:18241/sub/../../etc/passwd)
case "$c" in 400|404) got=yes ;; *) got=no ;; esac
check escape-four "$got" yes

check api-code "$(code http://127.0.0.1:18241/api/ping)" 200
check api-body "$(body http://127.0.0.1:18241/api/ping)" pong

c=$(code -X POST http://127.0.0.1:18241/)
case "$c" in 404|405) got=yes ;; *) got=no ;; esac
check post-root "$got" yes

check head-code "$(code -I http://127.0.0.1:18241/style.css)" 404  # files are served for GET only, as in 0.1.1 (docs/language-guide.md)
h=$(header Content-Length -I http://127.0.0.1:18241/style.css)
if [ -n "$h" ]; then got=yes; else got=no; fi
check head-length "$got" yes

check query-code "$(code 'http://127.0.0.1:18241/style.css?v=1')" 200
check query-body "$(body 'http://127.0.0.1:18241/style.css?v=1')" 'body{color:red}'

finish
