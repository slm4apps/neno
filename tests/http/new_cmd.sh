#!/bin/bash
source "$(dirname "$0")/lib.sh"

mkdir -p "$WORK/nw"

(cd "$WORK/nw" && "$NENO" new my-app) >"$WORK/new.out" 2>&1
newrc=$?
check newexit "$newrc" 0
for f in app.neno public/index.html README.md .gitignore; do
  if [ -f "$WORK/nw/my-app/$f" ]; then got=yes; else got=no; fi
  case "$f" in
    app.neno) check newapp "$got" yes ;;
    public/index.html) check newpage "$got" yes ;;
    README.md) check newreadme "$got" yes ;;
    .gitignore) check newignore "$got" yes ;;
  esac
done
if grep -Fq 'cd my-app' "$WORK/new.out"; then got=yes; else got=no; fi
check newcd "$got" yes
if grep -Fq 'neno run app.neno' "$WORK/new.out"; then got=yes; else got=no; fi
check newrun "$got" yes

before=$(find "$WORK/nw/my-app" -type f | wc -l | tr -d '[:space:]')
(cd "$WORK/nw" && "$NENO" new my-app) >"$WORK/repeat.out" 2>&1
rerunrc=$?
after=$(find "$WORK/nw/my-app" -type f | wc -l | tr -d '[:space:]')
check repeatrc "$([ "$rerunrc" -ne 0 ] && echo nonzero || echo zero)" nonzero
check repeatln "$(printf '%s\n' "$(<"$WORK/repeat.out")" | wc -l | tr -d '[:space:]')" 1
check repeatfiles "$after" "$before"

(cd "$WORK/nw" && "$NENO" new 'bad name') >"$WORK/badspace.out" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then refusal=refused; else refusal=accepted; fi
if [ -e "$WORK/nw/bad name" ]; then made=yes; else made=no; fi
check badspace "$refusal:$made" refused:no

(cd "$WORK/nw" && "$NENO" new 'a/b') >"$WORK/badslash.out" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then refusal=refused; else refusal=accepted; fi
if [ -e "$WORK/nw/a/b" ]; then made=yes; else made=no; fi
check badslash "$refusal:$made" refused:no

(cd "$WORK/nw" && "$NENO" new '.x') >"$WORK/baddot.out" 2>&1
rc=$?
if [ "$rc" -ne 0 ]; then refusal=refused; else refusal=accepted; fi
if [ -e "$WORK/nw/.x" ]; then made=yes; else made=no; fi
check baddot "$refusal:$made" refused:no

(cd "$WORK/nw" && "$NENO" new app_2-x) >"$WORK/goodname.out" 2>&1
rc=$?
check goodname "$rc" 0
if [ -d "$WORK/nw/app_2-x" ]; then got=yes; else got=no; fi
check gooddir "$got" yes

brc=$(build "$WORK/nw/my-app/app.neno" tmpl --yes)
check tmplbuild "$brc" 0
if [ "$brc" -eq 0 ]; then
  start tmpl 18201
  root=$(body http://127.0.0.1:18201/)
  case "$root" in *'<!doctype html>'*|*'<html'*) got=yes ;; *) got=no ;; esac
  check tmproot "$got" yes

  check tmplhello "$(body http://127.0.0.1:18201/hello)" "Hello, world"
  check tmplist0 "$(body http://127.0.0.1:18201/api/notes)" "[]"

  check tmpladd "$(code -X POST http://127.0.0.1:18201/api/notes -H 'Content-Type: application/json' -d '{"title":"A note"}')" 201
  notes=$(body http://127.0.0.1:18201/api/notes)
  case "$notes" in *'"title":"A note"'*) got=yes ;; *) got=no ;; esac
  check tmpllist "$got" yes

  page=$(body http://127.0.0.1:18201/index.html)
  case "$page" in *'<!doctype html>'*|*'<html'*) got=yes ;; *) got=no ;; esac
  check tmplhtml "$got" yes
  stop tmpl
fi

finish
