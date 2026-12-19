# Language guide

A tour of Neno, one idea at a time. The server examples on this page are copied from files in
`examples/`, and the name of the file is written with them. They were built with the model this
guide was checked against, so you can type along (one of them asks you to confirm a line, see
"Accounts and tokens"). The sentences for values, loops and phrases are in `examples/` too, or in
the tests that ship with the release. The tool is in
`docs/reference.md`, and every setting and its default is in `docs/settings.md`.

Contents: [the shape of a file](#the-shape-of-a-file), [routes and replies](#routes-and-replies),
[checking what arrives](#checking-what-arrives), [tables](#tables), [rows and JSON](#rows-and-json),
[before every request](#before-every-request), [accounts and tokens](#accounts-and-tokens),
[a few more sentences](#a-few-more-sentences), [serving a web page](#serving-a-web-page),
[values, loops and your own phrases](#values-loops-and-your-own-phrases), [files, settings and arguments](#files-settings-and-arguments), [numbers](#numbers),
[plugins](#plugins), [programs that are not servers](#programs-that-are-not-servers),
[how a line is read](#how-a-line-is-read), [habits that help](#habits-that-help).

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
neno run --time 15 examples/hello.neno
```

`neno run` builds the program, runs it and stops it after 15 seconds. `neno build examples/hello.neno` writes a
program called `hello` into the folder you are in, and you start that with `./hello`. By default a
built program listens on every network interface. Put `NENO_HOST=127.0.0.1` in front of it to keep
it to this machine while you try things.

A build of a file prints one line for each source line. This is `examples/hello.neno`:

<img src="img/build.svg" alt="A real build of examples/hello.neno: three source lines on the left, each with the line the tool prints (ok, bytes of code, cached or milliseconds), and the hex bytes the model emitted on the right." width="800">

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
  first.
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
the value, and `defaulting to` gives a value when the request does not send one.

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
twice. It is the line that stops one person deleting another person's note. With the model this
guide was checked against the build asks you about it, because the model is not sure of the
reading (see "How a line is read" below and `docs/errors.md`). Check the reading with
`neno build --show`, test the behaviour, and then accept it with `--yes`. A line like this is
exactly where you should test as well as read: see `docs/safety.md`.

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
dot, and links, are left out. Files answer `GET` only, as in 0.1.1: a `HEAD` request for a file (`curl -I`) answers 404,
like any path with no route for that method. Each example folder
(`examples/todo-ui/`, `examples/notes-ui/`, `examples/shortener-ui/`, `examples/petstore-ui/`,
`examples/conduit-ui/`) has a ready made page you can run.

## Values, loops and your own phrases

Neno is Turing complete. These are the sentences. Each is taken from a file in `examples/` or from the
tests of the release.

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
(`examples/games02/life.neno`, `examples/tools/sum-bytes.neno`):

```
remember 1 as i
repeat while the i is at most 5
  calculate the i plus 1 as i

for each y from 0 to 11
  log the y

for each b in the data
  calculate the total plus the b as total
```

- `from A to B` includes both ends.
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

A buffer is a row of bytes, counted from 0: `make a buffer of 100 bytes as board`,
`put the byte 35 at 7 of board`, `the byte at 7 of board`, `the length of the text`,
`the part of the text from 2 to 5`. `docs/terminal.md` has the full list for programs that are not servers.

A table can be kept in memory only. Its rows are not written to the data file and are gone when the
program stops (`examples/kept-in-memory.neno`):

```
there is a table hits with key and count as a number, kept in memory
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

A number written in a line is a whole number (`25`, `-3`, `0x1f`). A decimal is held as a text of digits and a point and
is exact: there is no floating point rounding. Write a decimal in quotes (`remember "2.5" as d`) or get one from
`divided by` (`calculate 25 divided by 10 as d`); `calculate`, `round` and the comparisons read both as numbers.
A bare `2.5` in a line stops the build with a "did you mean" that suggests these two forms; `neno lint FILE --write` puts every bare decimal in quotes (without `--write` it only shows the change).

- `calculate A divided by B as NAME` gives no value when B is 0, and so does `remainder`.
- `round V to N decimals as NAME` rounds half away from zero and holds the number with exactly N places
  (`to 1 decimal` is the same sentence for one place).
- `is less than`, `is more than`, `is at least` and `is at most` compare numbers.

## Plugins

A plugin is a file of Neno sentences (`define` blocks and the values they use) that you put in with one line:

```
use the NAME plugin
```

- The shell looks for `NAME.neno` in the folder of `--plugins` (or `NENO_PLUGINS`), then in `plugins/` beside your
  source, then in `~/.neno/plugins`.
- Its sha256 is written to the lock file the first time, and a plugin that has changed is refused.
- You call its phrases with `do "PHRASE" with A and B as R`, using the phrase names the plugin file defines.
- The default plugins (store, json, crypto, text, bytes, request, reply, rows, login and system) are Neno source built
  into every program: you do not write a `use` line for them. The storage is one of them, and `NENO_DB` names its file.

## Programs that are not servers

A program with no `serve on port` line is a program for a terminal: `when the program starts` and the sentences
above. Games and tools like this are in `examples/games02/` and `examples/tools/`; `docs/terminal.md` explains them.

A test is a program too: `neno test` runs every file that ends in `.test.neno` (`docs/testing.md`).

## How a line is read

The compiler is a small model. It reads one line at a time and writes the machine code of that line,
and it writes the routines underneath your lines too: the server, JSON, storage, passwords and tokens are
Neno programs that the model wrote, built together with yours. There is no C runtime and no C compiler in the
build. The shell around the model splits your file, names your text for the model so it never has to copy a
string, checks every answer, and places the pieces and links them into one program file.

Each line is its own unit, so a block or a string can be as long as you need. A line that is too long
for the model's reading window gets a message that offers to split it.

What every program adds, so you do not write it: each table gets an `id` column (1, 2, 3, never
reused), and every reply carries `Content-Length` and a `Content-Type` except on 204 and 304. A served file
also carries `X-Content-Type-Options: nosniff` and `Cache-Control: no-cache`. An HTTP/1.1 connection stays
open for the next request unless the client sends `Connection: close`.

- A line the model is not sure about is shown back to you with "did you mean". Nothing is guessed
  quietly. `neno build FILE --yes` accepts such readings and writes them to a file called `FILE.lock`
  (the source file name plus `.lock`, for example `notes.neno.lock`), so the same line does not ask
  again with the same model.
- A line the checks refuse stops the build and says why.

`docs/errors.md` shows what each of these looks like.

## Habits that help

- Write sentences the way the examples do. A looser wording often works, but it is a reading the
  model has to guess, and a guess is what the checks are for.
- Build with `neno build FILE --show` when a line matters. It prints what each line was compiled
  to, in plain words.
- Test the behaviour of anything about who may see or change what. Read `docs/safety.md` for why.
- Keep one idea per line. A shorter line is read with more confidence than a long one.
