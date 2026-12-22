# Language guide

Neno is a language for backend servers written in plain English sentences. A small model compiles
each line to machine code, and `neno` links the result into one native program that serves HTTP.
With Neno you can build a JSON API with tables, logins and signed tokens, a web page with its own
server, a small command line tool, or a game, all in files that read like this:

```
serve on port 8080

there is a table notes with title

when someone POSTs /notes
  add it to notes
  reply 201 with the new note as JSON

when someone GETs /notes
  find all the notes in notes
  reply with the notes as JSON
```

That is a whole server: it keeps notes in a table, stores a note sent as JSON and lists them all.
The examples in the rest of this guide are files in `examples/`, or a few lines of one, and each was built
with the release.

## Install and run in three commands

```
curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
neno run --time 15 ~/.neno/examples/hello.neno
curl http://127.0.0.1:8080/
```

Run the first command once, open a new terminal window, run the second, and run the third in another
window while the second is running. The third answers `Hello, world`. Neno runs on a Mac with Apple
silicon and on Linux (arm64 and x86-64); on Windows use WSL. `README.md` has the details of the installer,
and `neno new my-app` makes a small app to start from. The installed examples are in `~/.neno/examples/`;
the paths in this guide, such as `examples/crud.neno`, are relative to that folder.

## How this guide is organised

It goes from the smallest program to the whole language, and each part builds on the one before. Read
it in order the first time. Come back to a part by its name.

1. **A first server**: [the shape of a file](#the-shape-of-a-file), [routes and replies](#routes-and-replies),
   [checking what arrives](#checking-what-arrives).
2. **Data**: [tables](#tables), [rows and JSON](#rows-and-json), [before every request](#before-every-request),
   [accounts and tokens](#accounts-and-tokens), [a few more sentences](#a-few-more-sentences),
   [serving a web page](#serving-a-web-page).
3. **Programs**: [values, loops and your own phrases](#values-loops-and-your-own-phrases),
   [files, settings and arguments](#files-settings-and-arguments), [numbers](#numbers),
   [text, time and bytes](#text-time-and-bytes), [programs that are not servers](#programs-that-are-not-servers).
4. **Beyond the basics**: [many things at once](#many-things-at-once), [stopping and failing](#stopping-and-failing),
   [calling the system](#calling-the-system), [stacks](#stacks), [memory](#memory),
   [low-level sentences](#low-level-sentences), [plugins](#plugins).
5. **Working with the compiler**: [how a line is read](#how-a-line-is-read), [habits that help](#habits-that-help).

Other pages: the `neno` command and its exit codes in [`reference.md`](reference.md), every setting and its
default in [`settings.md`](settings.md), what the tool says when a line is not clear in
[`errors.md`](errors.md), tests in [`testing.md`](testing.md), terminal programs in [`terminal.md`](terminal.md),
what to check before a program goes public in [`safety.md`](safety.md) and [`production.md`](production.md),
and answers to common questions in [`faq.md`](faq.md). The sentences themselves are listed in
[`lang/grammar`](../lang/grammar).

## The shape of a file

A Neno file is plain text. It has these rules:

- Text is UTF-8. Indent with two spaces per level (a tab counts as one level).
- One sentence per line.
- A line that starts with `#` is a note and is ignored. Blank lines are ignored.
- Words are lowercase. The method words `GETs`, `POSTs`, `PUTs`, `PATCHes` and `DELETEs` are written
  exactly like that.
- Text is in double quotes. Numbers are digits only. A path starts with `/`, and `:name` inside a
  path is a parameter.
- A block is a top level sentence plus the lines indented under it. Blocks do not depend on each
  other.

`examples/hello.neno` is the smallest server:

```
# Hello world: the smallest Neno server.
# Run it with examples/run-hello.sh

# The port the server listens on.
serve on port 8080

# A visit to / answers with plain text.
when someone GETs /
  reply with "Hello, world"
```

`serve on port 8080` says where to listen. A `when someone ...` block runs when a request with that
method and path arrives, and its indented lines run in order. Build and run it:

```
neno run --time 15 ~/.neno/examples/hello.neno
```

`neno run` builds the program, runs it and stops it after 15 seconds. `neno build ~/.neno/examples/hello.neno` writes a
program called `hello` into the folder you are in, and you start that with `./hello`. By default a
built program listens on every network interface. Put `NENO_HOST=127.0.0.1` in front of it to keep
it to this machine while you try things.

A build of a file prints one line for each source line. This is `examples/hello.neno`:

<img src="img/build.svg" alt="A real build of examples/hello.neno: three source lines on the left, each with the line the tool prints (ok and the bytes of code, or milliseconds), and the hex bytes the model emitted on the right." width="800">

## Routes and replies

`examples/static-routes.neno` shows the reply forms:

```
serve on port 8080

when someone GETs /
  reply with "Welcome"

when someone GETs /about
  reply with "About us"

when someone POSTs /ping
  set the header "X-Reply" to "pong"
  reply 201 with "pong"

when someone DELETEs /session
  reply 204

when someone GETs /gone
  reply 410
```

- `reply with "text"` answers 200 with text.
- `reply 201 with "text"` answers with the status you write.
- `reply 204` answers with a status and no body.
- `set the header "X-Reply" to "pong"` adds a header to the reply.

Once a block has replied, nothing after that line in the block runs. A path that has a route for
other methods answers 405 and lists the methods it has in an `Allow` header. A path with no route
answers 404.

If you write the same route twice, the build warns you that the first one wins, because the first
block that replies ends the request.

## Checking what arrives

`examples/validation.neno` reads the query string and the body:

```
serve on port 3000

when someone GETs /hello
  if the name in the query is missing, reply 400 with "who are you?"
  reply with the name in the query

when someone POSTs /signup
  the body must have a name and an email
  if the name in the body is empty, reply 400 with "name is empty"
  if the age in the body is less than 18, reply 400 with "too young"
  reply 201 with "welcome"
```

- `the name in the query` is the `?name=` part of the address. `the name in the body` is a field of
  the JSON body. `the id in the path` (below) is a `:id` parameter of the route.
- `the body must have a name and an email` replies 400 with `missing field: email` and stops, when a
  field is missing. The first missing one is reported.
- `if ..., reply ...` is a one line condition. A value that was never sent is missing. A value that
  was sent as an empty string is empty. These are not the same, and `is missing` is true only for the
  first. To act on a value that was sent, test `is missing` first:
  `if the name in the query is missing, reply with "none"`, then the reply for a value that was sent
  on the next line.
- `is less than` and `is more than` compare numbers. If either side is not a plain number such as
  `18` or `2.5`, the condition is false.

Built and run, `GET /hello` answers 400 `who are you?`, `GET /hello?name=Ada` answers `Ada`, and a
`POST /signup` with only a name answers 400 `missing field: email`.

## Tables

`examples/crud.neno` keeps users in a table and has a route for each of create, read, update and
delete:

```
serve on port 8080

there is a table users with name and email

when someone GETs /users
  find all the users in users
  reply with the users as JSON

when someone GETs /users/:id
  find the user in users whose id is the id in the path
  if there is none, reply 404 with "not found"
  reply with the user as JSON

when someone POSTs /users
  the body must have a name and an email
  add it to users
  reply 201 with the new user as JSON

when someone PUTs /users/:id
  find the user in users whose id is the id in the path
  if there is none, reply 404 with "not found"
  update the user with it
  reply with the user as JSON

when someone DELETEs /users/:id
  find the user in users whose id is the id in the path
  if there is none, reply 404 with "not found"
  remove the user
  reply 204
```

- `there is a table users with name and email` declares a table. Every table also gets an `id`
  that the program makes (1, 2, 3, never reused). Data is stored in an append-only file, named by
  `NENO_DB` (default `store.log` in the folder the program starts in). The program keeps the rows in
  memory and writes each add, change and delete at the end of the file.
- `find all the users in users` holds every row under the name `the users`. `find the user in users
  whose id is the id in the path` holds one row under `the user`, or holds none.
- `if there is none` is true after a `find` found nothing.
- `it` is the request body. `add it to users` inserts the declared fields found in the body, and
  `the new user` is the row that was just added.
- `update the user with it` writes the fields present in the body. `remove the user` deletes the row.
- `as JSON` sends a row as an object like `{"id":1,"name":"Ada","email":"a@example.com"}` and a list
  as an array.

Fields can say more about themselves. These declarations are all from the web page examples:

```
there is a table todos with title, done as true or false defaulting to false, created as a time
```

(from `examples/todo-ui/todo.neno`)

```
there is a table links with code as unique, url, hits as a number defaulting to 0, created as a time
```

(from `examples/shortener-ui/shortener.neno`)

A field is text unless you say otherwise. `as a number` and `as true or false` give it that type,
`as a time` is filled in with the time the row was added, `as unique` asks that no two rows share
the value, and `defaulting to` gives a value when the request does not send one. A flag that is on
until someone turns it off is written `visible as true or false defaulting to true`:

```
there is a table notes with text, visible as true or false defaulting to true
```

## Rows and JSON

Everything stored goes in and out as JSON. The petstore example (`examples/petstore-ui/petstore.neno`)
shows an `if` with a block and an `otherwise`, filtering with `whose`, and a validation reply in the
shape many web clients expect:

```
when someone GETs /api/pets
  if the status in the query is missing
    find all the pets in pets
  otherwise
    find all the pets in pets whose status is the status in the query
  reply with the pets as JSON

when someone POSTs /api/pets
  the body must have a name and a status
  if the status in the body is not "available" and the status in the body is not "pending" and the status in the body is not "sold"
    reply 422 with the error "must be available, pending or sold" for "status"
  add it to pets
  reply 201 with the new pet as JSON
```

- An `if` with nothing after the condition runs the indented lines. `otherwise` runs when the last
  `if` in the same block did not.
- `reply 422 with the error "..." for "status"` answers
  `{"errors":{"status":["must be available, pending or sold"]}}`.
- Conditions can be joined with `and` and `or`.
- `find ... whose` also takes `is less than`, `is more than` and `contains`, and several tests joined by all `and` or all `or`:
  `find all the pets in pets whose price is less than 10 and status is "sold"`.

The blog example (`examples/conduit-ui/conduit.neno`) wraps a reply under a key:

```
when someone POSTs /api/users
  the body must have a username and an email
  add it to users
  reply 201 with the new user as JSON in "user"
```

When the name of a field is itself a value (it came in a request, or a phrase took it), reach the field with
`the field named`:

```
when someone PUTs /items/:id/note
  find the item in items whose id is the id in the path
  if there is none, reply 404 with "not found"
  set the field named "note" of the item to "seen"
  remember the field named "note" of the item as note
  reply with the note
```

- `set the field named NAME of the ROW to VALUE` changes one field of a row that a `find` holds, and
  `set the field named NAME of the new ROW to VALUE` changes the row that `add` just made. NAME can be
  a quoted name or any value that holds one.
- `the field named NAME of the ROW` is the value of that field, or missing when the row or the field is not there.
- To read a field of the row that `add` just made, `find` the row again and read
  `the field named NAME of the ROW` from the row that `find` holds.

## Before every request

`examples/auth.neno` shows the rules that run before a route, and the error handler:

```
serve on port 8080

before every request
  log "request received"

before requests to /secret
  if the header "Authorization" is not "Bearer letmein", reply 401 with "please log in"

when someone GETs /
  reply with "public page"

when someone GETs /secret
  reply with "the secret is 42"

when something goes wrong
  reply 500 with "something broke"
```

- `before every request` runs first on every request. `before requests to /secret` runs first on
  requests to `/secret` and below it (`/secret/x`, not `/secretive`).
- Rules run in the order they are written, all before any route. A rule that replies ends the
  request. A rule that does not reply lets the request go on.
- `log "text"` writes a line to standard output.
- `when something goes wrong` runs when a handler fails and no reply has been sent. Without it the
  answer is 500 `internal error`.
- `is not` is also true when the value is missing, so a request with no `Authorization` header is
  turned away too.

The fixed word `letmein` is only there to show the shape. For real accounts use tokens, below.

## Accounts and tokens

`examples/notes-ui/notes.neno` has sign up, login and notes that belong to one person:

```
there is a table users with email as unique, password
there is a table notes with owner as a number, title, text

when someone POSTs /api/signup
  the body must have an email and a password
  hash the password in the body as secret
  add it to users
  set password of the new user to the secret
  reply 201 with "ok"

when someone POSTs /api/login
  find the user in users whose email is the email in the body
  if the password in the body matches the password of the user
    sign a token for the id of the user as session
    reply with the session
  otherwise reply 401 with "wrong email or password"
```

- `hash the password in the body as secret` makes a salted hash and holds it as `the secret`. The
  password itself is never stored. `set password of the new user to the secret` puts the hash in the
  row that was just added.
- `matches` checks a password against a stored hash.
- `sign a token for the id of the user as session` makes a signed token (HS256) that holds who it
  is for. The key is `NENO_SECRET`, and tokens last `NENO_TOKEN_DAYS` days (default 30).

Then a route that only shows a person their own notes:

```
when someone GETs /api/notes
  read the token in the bearer token as person
  if there is none, reply 401 with "log in first"
  find all the notes in notes whose owner is the person
  sort the notes by id descending
  reply with the notes as JSON
```

and one that only lets them delete their own:

```
when someone DELETEs /api/notes/:id
  read the token in the bearer token as person
  if there is none, reply 401 with "log in first"
  find the note in notes whose id is the id in the path and owner is the person
  if there is none, reply 404 with "no such note"
  remove the note
  reply 204
```

`read the token in the bearer token as person` checks the `Authorization: Bearer ...` header. If the
token is missing, forged or expired, `if there is none` is true. Otherwise `the person` holds who the
token was made for.

Read the line `find the note in notes whose id is the id in the path and owner is the person`
twice. It is the line that stops one person deleting another person's note. The build accepts it
without a question, and a delete by the wrong person answers 404 `no such note`. A model that is not sure
of a line like this shows it back to you (see "How a line is read" below and `docs/errors.md`), and a
line can be read wrongly without any question. Check the reading with `neno build --show` and test the
behaviour with two accounts, as above: see `docs/safety.md`.

## A few more sentences

The URL shortener (`examples/shortener-ui/shortener.neno`) has the rest of the everyday sentences:

```
when someone POSTs /api/links
  the body must have a url
  if the url in the body starts with "http"
    add it to links
    make a random code of 6 characters as code
    set code of the new link to the code
    reply 201 with the new link as JSON
  otherwise reply 422 with the error "must start with http" for "url"
```

```
when someone GETs /go/:code
  find the link in links whose code is the code in the path
  if there is none, reply 404 with "no such link"
  increase hits of the link by 1
  redirect to the url of the link
```

- `starts with` is a text test.
- `make a random code of 6 characters as code` makes letters and digits from the system's random
  source.
- `increase hits of the link by 1` adds to a number field of a row you hold.
- `redirect to ...` answers 302 with a `Location` header.

From the blog example (`examples/conduit-ui/conduit.neno`) come a few more:

```
make a slug from the title in the body as slug
```

```
show page the page in the query of articles with 10 per page
```

```
find all the articles in articles whose author is among the target of the follows
```

```
allow requests from "*"
```

`allow requests from "*"` lets any web page call the server, which suits a demo. Name the one
origin you want for anything real.

## Serving a web page

Four of the examples hold a web page next to the source file, in a folder called `public`:

```
serve the files in "public"
```

The build writes every file of that folder next to the program, under the same folder name, so the
program answers the page and the API. Start the program from the folder that holds `public`. `/` serves
`index.html`. The folder must be inside the folder of the source file. Files whose names start with a
dot, and links, are left out. Files answer `GET` only: a `HEAD` request for a file (`curl -I`) answers 404,
like any path with no route for that method. Each example folder
(`examples/todo-ui/`, `examples/notes-ui/`, `examples/shortener-ui/`, `examples/petstore-ui/`,
`examples/conduit-ui/`) has a ready made page you can run.

## Values, loops and your own phrases

Neno is Turing complete. These are the sentences. Each one builds and runs with the release; some are in
files in `examples/` and the others are in the tests that ship with it.

`remember` holds a value under a name. Write `the NAME` when you use it:

```
remember 0 as total
remember "hello" as greeting
calculate the total plus 5 as total
```

- A `remember` at the top of the file (not under a `when` or a `define`) is a value that lives for the whole
  program and is seen by every handler and phrase. A `remember` inside a phrase belongs to that phrase.
- `calculate A plus B as NAME`, and `minus`, `times`, `divided by` and `remainder`, one operation per line.
- `join A and B as NAME` joins two texts.

`repeat while` runs its lines for as long as the condition holds. `for each` walks a list or a range
(`examples/games/life.neno`, `examples/tools/sum-bytes.neno`):

```
remember 1 as i
repeat while the i is at most 5
  calculate the i plus 1 as i

for each y from 0 to 11
  log the y

for each b in the data
  calculate the total plus the b as total
```

- `from A to B` includes both ends. (`the part of the text from 2 to 5` is different: it gives the bytes 2, 3 and 4, so `hello world` gives `llo`.)
- `for each X in the LIST` walks a held list, or each byte of a buffer.
- There is no `break`: change the value the `repeat while` condition looks at.
- Tests are `is`, `is not`, `is more than`, `is less than`, `is at least` and `is at most`.

`define` gives a sentence of your own a name. `give back` is what it answers, and `do` calls it:

```
define "double" taking n
  calculate the n times 2 as n
  give back the n

do "double" with 21 as answer
```

- `taking x and y` (or `taking x, y and z`) names the values it takes.
- A phrase has its own values. It can use the buffers and the `remember` lines made at the top of the file.
- `do "NAME" with A and B as R` calls it. Write `as R` even when you do not need the answer.
- A phrase can carry a short description of how it reads, with `said as` after its name. The call
  stays `do "NAME" with ...`:

  ```
  define "label" said as "label ITEM" taking item
    join "<" and the item as t
    give back the t
  ```

A buffer is a row of bytes, counted from 0: `make a buffer of 100 bytes as board`,
`put the byte 35 at 7 of board`, `the byte at 7 of board`, `the length of the text`,
`the part of the text from 2 to 5` (bytes 2, 3 and 4: the end is not included). `docs/terminal.md` has the full list for programs that are not servers.

A table can be kept in memory only. Its rows are not written to the data file and are gone when the
program stops (`examples/kept-in-memory.neno`):

```
there is a table hits with key and count as a number, kept in memory
```

Rows of such a table are added with `add a row to` and the values they get, and are read back with
`find all the rows in`:

```
when someone POSTs /hit
  add a row to hits with key as the key in the body and count as 1
  reply with "ok"

when someone GETs /hits
  find all the rows in hits
  reply with the rows
```

## Files, settings and arguments

These sentences work in a start step and in a request (`examples/tools/sum-bytes.neno` uses the first two):

- `read the bytes of the file "input.bin" as data` and `write V to the file "out.txt"` read and write a file.
  `write the first 5 bytes of V to the file "out.txt"` writes only the start of V.
  The path is inside the files folder (`NENO_FILES`, else the folder you start the program in): no leading `/`, no `..`.
  A path that is not, a file that cannot be written, or an N that is more than the length of V writes a message
  on standard error; a start step then stops with exit 1, a request ends with no reply.
- `the setting "NAME"` is the environment variable NAME, and has no value when it is not set.
- `the argument 1` is the first word after `--` on the command line (`./app -- in.bin out.bin`), `the argument 2`
  the next, and so on. It has no value when there is no such word.
- `remove everything from NAME` deletes every row of the table NAME.

## Numbers

A number written in a line is a whole number (`25`, `0x1f`). A negative number cannot be written in a line (`remember -3 as n`
stops the build): make one with `calculate 0 minus 3 as n`, or as the answer of a `minus`. A decimal is held as a text of digits and a
point and is exact: there is no floating point rounding. Write a decimal in quotes (`remember "2.5" as d`) or get one from
`divided by` (`calculate 25 divided by 10 as d`); `calculate`, `round` and the ordering tests read both as numbers.
A bare `2.5` in a line stops the build with a "did you mean" that suggests these two forms. `neno lint FILE` asks the same
about every bare decimal and changes nothing, with or without `--write` (`--write` only corrects capitals and extra spaces).

What a decimal in quotes does, where it is a number and where it is a text:

- `is` and `is not` compare texts by their characters: `"1.50" is "1.5"` is false, `"007" is "7"` is false, and
  `"7" is 7` is true (a number is its digits).
- `is more than`, `is less than`, `is at least` and `is at most` compare by value when both sides are plain decimals:
  `"1.50" is at least "1.5"` is true and `"10" is more than "9"` is true. A text that is not a plain decimal (`"1e3"`,
  `"+7"`, `".5"`) matches none of them. For equal values use `is at least` and `is at most` together, or a number field.
- `calculate` reads them as numbers and gives the shortest form: `"1.50" plus "1.5"` is `3`, `"1.5" plus 1` is `2.5`.
  `join` keeps the characters as written.
- In a table, a text field keeps what was sent (`"2.5"` stays `"2.5"`, and `find ... whose label is "1.50"` finds only the
  rows that hold exactly `1.50`). A number field compares by value and stores the normal form: `1.50` is stored as `1.5`,
  `"007"` as `7`, and `find ... whose n is 1.50` finds every row whose n is 1.5. A text that is not a number sent to a number
  field is refused with `invalid field: n`.
- `sort` by a text field puts plain decimals first, by value (9 before 10); a number field sorts by value.

- A whole number is held in 64 bits with a sign, so it runs from -9,223,372,036,854,775,808 to 9,223,372,036,854,775,807. When
  `plus`, `minus` or `times` would go past that, the answer is the exact decimal of the digits. It never wraps round.
- `calculate A divided by B as NAME` gives no value when B is 0, and so does `remainder`.
- `round the NAME to N decimals as RESULT` rounds half away from zero and holds the number with exactly N places
  (`to 1 decimal` is the same sentence for one place): `remember "9.876" as scaled` then
  `round the scaled to 1 decimal as r` holds `9.9`.
- `is less than`, `is more than`, `is at least` and `is at most` compare numbers.
- On whole numbers, `calculate A and bits B as N`, `or bits`, `xor bits`, `shifted left by` and `shifted right by` work on the bits
  (`calculate 12 and bits 10 as n` gives 8).

## Text, time and bytes

- Text is bytes. `the length of the text` and `the part of the text from 2 to 5` count bytes, so a letter that is written with
  more than one byte (`é`) counts as that many.
- A field written `as a time` holds the time the row was added as UTC text, in the form `2026-12-19T10:30:00Z`. The program
  has no time zone: change the zone where the text is shown.
- `remember the current time as stamp` holds the time now, as the same kind of UTC text.

To take a text apart byte by byte, find where things are and copy the part you need:

```
when the program starts
  remember "key: value; next" as line
  remember the position of ":" in the line from 0 as colon
  remember the position in the line from 4 of the first byte that is not one of " :" as start
  remember the position in the line from 4 of the first byte that is one of ";," as stop
  make a buffer of 5 bytes as word
  copy 5 bytes from 5 of line to 0 of word
  log the word
```

- `the position of ":" in the line from 0` is where the first `:` is, counting from byte 0 (here 3).
- `the position in the line from 4 of the first byte that is one of ";,"` is where the first byte from that
  set is (here 10), and `... that is not one of " :"` is where the first byte outside it is (here 5).
  Each is missing when there is no such byte.
- `copy 5 bytes from 5 of line to 0 of word` copies bytes 5 to 9 of `line` into `word` from its byte 0 (`word`
  holds `value`). The copy fails when it would read or write outside either one.

## Many things at once

Your lines run one at a time, so two requests never change a `remember`, a buffer or a table at
the same moment, and `increase` and `decrease` never lose a count.

- `start "NAME" in the background` (or `start "NAME" in the background with A and B`) starts a phrase as a task beside the
  request or the start step that asked for it. Nothing comes back from it. The program ends when the start step and every task
  are done. A task that fails is reported on standard error and the program goes on.
- `wait N seconds` pauses processing for N whole seconds. In a server, requests that arrive meanwhile are answered after
  the pause. N is a number from 0 to 86400, or a name that holds one. `wait 0 seconds` goes on at once. A word, a number
  below 0 or a number above 86400 fails the statement with a message (see `fail with the message` below).
- `wait until C can be read, at most N seconds` and `wait until C can be written, at most N seconds` pause until the
  connection or file C has data (or has room) or the time is over. N has the same range.
- `take over the connection as C` is for a request that wants to write its own reply. The core sends no reply and does not
  close the connection: C holds its number, you write to it with `ask the system for call 64` and close it with call 57.
  Only a request has a connection, so in a start step the statement fails, and taking over twice in one request fails too.

```
when someone GETs /take
  take over the connection as c
  ask the system for call 64 with the c, "HTTP/1.1 200 OK\nConnection: close\nContent-Type: text/plain\n\n", 58 as w
  ask the system for call 64 with the c, "taken", 5 as w2
  ask the system for call 57 with the c as w3
```

## Connections and external services

Neno can **receive HTTP requests** through its routes, including REST endpoints and incoming webhooks. `take over the connection` works on the existing inbound connection; it does not open a connection to another service.

For **outbound communication**, Neno does not yet ship a high-level HTTP or HTTPS client. There are two lower-level options:

- A plugin can open a socket and exchange bytes using [system calls](#calling-the-system). The plugin is responsible for implementing the protocol.
- A program can `use the proc plugin` and call `proc.spawn` to run an installed CLI such as `curl`. Pass the executable path and arguments (one argument per line), then use `proc.wait` to get the exit status. If you need to capture the response, the plugin also provides pipes. This launches the executable directly, not through a shell; `curl` is a separate dependency. Pass a request timeout to the CLI and handle a nonzero exit. The subprocess does not bypass the sandbox: on macOS, the default sandbox allows network connections only to the same machine. See [Safety](safety.md) for platform differences.

For the native outbound HTTP/HTTPS client and remote database plugins, see the [external communication roadmap](../ROADMAP.md#external-communication).

## Stopping and failing

- `stop with the error V` writes V on standard error and ends the program with exit status 1. `stop with the error V and N`
  ends it with the status N (1 to 255; any other number gives 1).
- `fail with the message V` writes V on standard error and ends the program the same way; in a start step the exit status
  is 1. V is a text or a name that holds one.
- Both end the whole program, so in a server they stop the server. To turn one request down, reply with an error status.

```
if the argument 2 is missing, stop with the error "need two" and 3
fail with the message "the data file is damaged"

when someone GETs /hello
  if the name in the query is missing, reply 400 with "need a name"
```

## Calling the system

`ask the system for call N as R` asks the system for its call number N (the Linux numbers) and holds the answer under R.
`ask the system for call N with A, B and C as R` gives it up to six values: numbers, texts or buffers. The calls come from a
fixed list, and a number outside it is refused. The answer is the system's own: a number below 0 means the call failed
(`-9` is a number it does not know, `-11` is nothing to read yet). A buffer is checked against its length, and a count past its
end answers `-14`. Plugins such as `terminal` and `args` are written with these two sentences (`plugins/terminal.neno`,
`plugins/args.neno`).

```
ask the system for call 57 with the fd as closed
ask the system for call 64 with 2, the line and the n as put
ask the system for call 172 as pid
```

## Stacks

A stack is a place to keep a running piece of code, so a program can switch between pieces of work itself. `make a stack of N
bytes as S` makes an empty one and holds its number under S. Use N of 0 for the code you are in: the place where it is saved
when you leave it. `make a stack of N bytes for "PHRASE" as S` makes a stack that runs the phrase PHRASE when it is first
switched to. N must be at least 16384, and the phrase must exist. `switch from the stack in A to the stack in B` saves the
running code in A and carries on in B. When a phrase on a stack ends, the stack that last switched to it carries on.
Switching to a stack that has ended, to a name that holds no stack, or to the stack you are in fails the statement.

```
make a stack of 0 bytes as home
make a stack of 65536 bytes for "worker" as w
switch from the stack in home to the stack in w
```

## Memory

A program takes the memory it needs as it runs. Neno puts no limit of its own on the total. What you write decides how
much it needs.

How it works:

- At start the program asks the system for one very large range of addresses with no access (16 TiB on Linux, 1 TiB on a Mac).
  This is a promise of addresses, not memory: nothing is used until a part is opened. If the system says no, the program asks for
  a range one eighth smaller, and again, down to 1 MiB.
- `NENO_MAX_MEMORY` (`docs/settings.md`) sets the size of that range. `NENO_MAX_MEMORY=64M ./app` gives a program that may use
  64 MiB, and when it needs more it stops with exit 72.
- The program opens the range in steps of 1 MiB as buffers, texts, lists and rows need room. Pages the program has not
  touched take no memory.
- Whatever a phrase makes (a buffer, a `join`, a row, a list) is kept until that phrase ends. Then it is cleared and the room is
  used again. A value the phrase gives back is copied out before that happens.
- A buffer or a `remember` written at the top of the file lasts as long as the program.
- The program never hands pages back to the system. What it shows as used is the most it has needed, not what it holds now.

What grows it:

- Each `make a buffer`, each `join` and each `read the bytes of the file` takes room for its result.
- A loop does not give room back at the end of each pass, only when the phrase that holds the loop ends. A `for each` that makes
  a text on every pass over a million rows holds a million texts. Put the work of one pass in a phrase of its own and call it
  from the loop: the room comes back each time it ends.
- Each connection and each request is held by a phrase, so its memory is cleared when the reply is sent.
- The rows of your tables (see the sizes below), and every table `, kept in memory`, live in the program's memory.

What you can do to keep it small:

- Ask for what you need. `find all the notes in notes whose owner is the owner` holds only those rows, and `NENO_MAX_ROWS`
  cuts every list of rows.
- Keep a table in memory only for small things that are rebuilt (counters, a cache). Every change to a table, in the file or in
  memory, adds a whole new row to the program's memory, so a table that is changed all day is a poor fit for memory.
- Remember a number, not a list, when a number is all you need.
- Make a buffer once at the top of the file and reuse it, instead of making one on each request.

Sizes that are fixed:

- All tables share one data area of 8 MiB (8,388,608 bytes), the same as the data file. A file that is bigger stops the program
  when it starts. When the area is full, an `add` or an `update` fails and the request gets the answer for a store that said no
  (500, or your `when something goes wrong` block).
- Nothing compacts the data file while the program runs: each change adds to it.
- A table row is also given a place in an index. The index holds 65,536 places, one for each row ever added, and a deleted
  row keeps its place.
- A list of rows can be 4 MiB. A reply can be 4 MiB: a bigger one is answered with a short 500 (`the reply is too large`) and the
  program goes on. A request body can be 1 MiB.
- The whole queue of `start ... in the background` calls holds 4 MiB of names and values over the life of the program.

When the system will not open more of the range, the program stops at once, writes `neno: stopped: out of memory` and a short reason on
standard error, and ends with exit 72. When a buffer or a list is written past its end, it stops the same way with a line that says so and exit 73.
When the machine itself has no memory left, the system ends the program
with the signal KILL (a shell shows 137). `docs/production.md` shows how to watch the memory of a program and set a cap.

## Low-level sentences

Most programs never need these. They are here so that every sentence the compiler reads is written down.

```
when someone GETs /
  remember the address of the caller as address
  reply with the address
```

- `the address of the caller` is the network address of the client that sent the request, as text. Outside a
  request it is missing.
- `the sum of N products of the half words at A of FIRST and the words at B of SECOND` multiplies N pairs and
  adds them up: each signed 16-bit value read from the buffer FIRST (from byte A on) times the signed 32-bit
  value at the same place in SECOND (from byte B on), little-endian, with a 64-bit sum. It is for number
  crunching over packed weights, for example
  `remember the sum of 2 products of the half words at 0 of weights and the words at 0 of inputs as v`.
  `examples/engine/engine-slow.neno` computes the same sums with a loop over the two buffers, and is the engine
  example that builds with this release.

## Plugins

A plugin is a file of Neno sentences (`define` blocks and the values they use) that you put in with one line:

```
use the NAME plugin
```

- The shell looks for `NAME.neno` in the folder of `--plugins` (or `NENO_PLUGINS`), then in `plugins/` beside your
  source, then in `~/.neno/plugins`.
- Its sha256 is written to the lock file the first time, and a plugin that has changed is refused until you
  accept it with `neno build FILE.neno --repin` (`docs/reference.md`, "Lock files").
- You call its phrases with `do "PHRASE" with A and B as R`, using the phrase names the plugin file defines.
- The default plugins (store, json, crypto, text, bytes, request, reply, rows, login and system) are Neno source built
  into every program: you do not write a `use` line for them. The storage is one of them, and `NENO_DB` names its file.

## Programs that are not servers

A program with no `serve on port` line is a program for a terminal: `when the program starts` and the sentences
above. Games and tools like this are in `examples/games/` and `examples/tools/`; `docs/terminal.md` explains them.

A test is a program too: `neno test` runs every file that ends in `.test.neno` (`docs/testing.md`).

## How a line is read

The compiler is a small model. It reads one line at a time and writes the machine code of that line,
and it writes the routines underneath your lines too: the server, JSON, storage, passwords and tokens are
Neno programs that the model wrote, built together with yours. The shell around the model splits your file, names your text for the model so it never has to copy a
string, checks every answer, and places the pieces and links them into one program file.

Each line is its own unit, so a block or a string can be as long as you need. A line that is too long
for the model's reading window gets a message that offers to split it.

What every program adds, so you do not write it: each table gets an `id` column (1, 2, 3, never
reused), and every reply carries `Content-Length` and a `Content-Type` except on 204 and 304. A served file
also carries `X-Content-Type-Options: nosniff` and `Cache-Control: no-cache`. An HTTP/1.1 connection stays
open for the next request unless the client sends `Connection: close`.

- A line the model is not sure about is shown back to you with "did you mean". Nothing is guessed
  quietly. `neno build FILE --yes` accepts such readings and writes them to a file called `FILE.neno.lock`
  (the source file name plus `.lock`, for example `notes.neno.lock`), so the same line does not ask
  again with the same model. The lock file also pins the Neno version, the model and your plugins;
  `docs/reference.md`, "Lock files", says what is in it, how to update it (`--repin`) and how to turn it off.
- A line the checks refuse stops the build and says why.

`docs/errors.md` shows what each of these looks like.

## Reserved words

Some words belong to the language, so they cannot be a name. More on [the reserved words page](reserved-words.md).

<!-- reserved-words:begin -->
<!-- generated from the `reserved` line of lang/grammar by tools/docs/reserved_words.neno; do not edit by hand -->
78 reserved words. None of them can be the name of a table, a field or a held value; inside a quoted string, or as a key of the JSON a program reads or writes, they are ordinary text.

- `a`, `address`, `all`, `among`, `an`, `and`, `argument`, `as`, `at`
- `background`, `bearer`, `bits`, `body`, `buffer`, `byte`, `bytes`
- `caller`, `connection`, `contains`, `current`
- `defaulting`, `descending`
- `each`, `empty`, `error`, `everything`
- `false`, `field`, `file`, `files`, `first`, `followed`, `for`, `from`
- `have`, `header`
- `if`, `in`, `is`, `it`
- `kept`
- `least`, `length`, `less`
- `matches`, `memory`, `missing`, `more`, `most`, `must`
- `new`, `none`, `not`, `number`
- `of`, `or`, `otherwise`
- `part`, `path`, `position`, `program`
- `query`
- `repeat`
- `setting`, `stack`, `starts`, `system`
- `than`, `the`, `there`, `time`, `to`, `token`, `true`
- `unique`
- `while`, `whose`, `with`
<!-- reserved-words:end -->

## Habits that help

- Write sentences the way the examples do. A looser wording often works, but it is a reading the
  model has to guess, and a guess is what the checks are for.
- Build with `neno build FILE --show` when a line matters. It prints what each line was compiled
  to, in plain words.
- Test the behaviour of anything about who may see or change what. Read `docs/safety.md` for why.
- Keep one idea per line. A shorter line is read with more confidence than a long one.
