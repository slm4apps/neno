# Language guide

A tour of Neno, one idea at a time: servers first, then (from "Values and `calculate`" on) the sentences for programs that run once. Every code block on this page is copied from a file in
`examples/`, and the name of the file is written above it. They were built with the model this
guide was checked against, so you can type along (one of them asks you to confirm a line, see
"Accounts and tokens"). The tool is in
`docs/reference.md`, and every setting and its default is in `docs/settings.md`.

Contents: [the shape of a file](#the-shape-of-a-file), [routes and replies](#routes-and-replies),
[checking what arrives](#checking-what-arrives), [tables](#tables), [rows and JSON](#rows-and-json),
[before every request](#before-every-request), [accounts and tokens](#accounts-and-tokens),
[a few more sentences](#a-few-more-sentences), [serving a web page](#serving-a-web-page), [values and `calculate`](#values-and-calculate),
[loops](#loops), [bytes and files](#bytes-and-files), [programs that run once](#programs-that-run-once),
[your own phrases and plugins](#your-own-phrases-and-plugins), [words that cannot be names](#words-that-cannot-be-names),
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

The program is sandboxed and stops after 15 seconds. `neno build examples/hello.neno` writes a
program called `hello` into the folder you are in, and you start that with `./hello`. By default a
built program listens on every network interface. Put `NENO_BIND=127.0.0.1` in front of it to keep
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
  that the runtime makes (1, 2, 3, never reused). Data is stored in SQLite, in the file named by
  `NENO_DB` (default `neno.db` in the folder the program starts in).
- `find all the users in users` holds every row under the name `the users`. `find the user in users
  whose id is the id in the path` holds one row under `the user`, or holds none.
- A `whose` filter that compares with `true`, `false` or a number (for example `whose done is false`) is refused by the checks: the build stops with a message and nothing wrong is built. Write the value as text or rephrase the line. A later version fixes this.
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
- Conditions can be joined with `and` and `or`. The build reads a long chain one condition at a
  time and says so (`a chain of 3 conditions is read one condition at a time`).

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

The build puts every file in that folder inside the program, so one executable answers the page and
the API. `/` serves `index.html`. The folder must be inside the folder of the source file. Files
whose names start with a dot, and links, are left out. Each example folder
(`examples/todo-ui/`, `examples/notes-ui/`, `examples/shortener-ui/`, `examples/petstore-ui/`,
`examples/conduit-ui/`) has a ready made page you can run.

## Values and `calculate`

`remember` holds a value under a name, and `calculate` works with held values. From `examples/games/life.neno`:

```
remember 16 as wide
remember 12 as high
```

```
calculate the y times the wide as spot
calculate the spot plus the x as spot
```

The words are `plus`, `minus`, `times`, `divided by`, `remainder`, `and bits`, `or bits`, `xor bits`, `shifted left by` and
`shifted right by`. Numbers can be written in hex (`0xFF`).

- `divided by` gives a fraction: 7 divided by 2 is 3.5. A whole result comes from `shifted right by`, or from taking the
  `remainder` away first.
- Dividing by zero, a remainder by zero and a shift by more than 63 give none, not an error.
- A text has no escape sequences: `"\n"` is two characters.

## Loops

Every loop has its bound written. From `examples/tools/sum-bytes.neno`:

```
for each b in the data
  calculate the total plus the b as total
```

`for each X in V` walks a held list or a buffer (one number per byte). From `examples/games/life.neno`:

```
for each y from 0 to 11
  for each x from 0 to 15
    do "neighbours" with the x and the y as n
```

`for each X from A to B` includes both ends, and the body does not run when A is above B. A loop stops with a message when it
would run more than `NENO_MAX_LOOP` passes (16,777,216 by default). Over a text, `for each ... in` runs zero times: walk a text
with a counted loop and `the byte at`. There is no open-ended loop.

## Bytes and files

A buffer is a fixed number of bytes, each a whole number from 0 to 255. From `examples/games/life.neno`:

```
make a buffer of 192 bytes as board
```

```
put the byte 1 at 18 of board
```

```
give back the byte at the spot of board
```

`the length of V` is the size of a buffer, or the number of bytes of a text before its first zero. A byte outside 0 to 255 fails
the run with a message. Reading past the end of a buffer gives none, and writing past the end fails. A buffer is at most
`NENO_MAX_BUFFER` bytes (64 MiB by default).

Files are read and written inside the folder `NENO_FILES` names (the folder the program starts in by default). A path that starts
with `/` or has a `..` part is refused. A missing file, or one bigger than `NENO_MAX_BUFFER`, is read as none. The sentences are
`read the bytes of the file V as NAME`, `write V to the file P` and `write the first N bytes of V to the file P`.

## Programs that run once

A program with a `when the program starts` block needs no `serve on port`. It runs the block and exits 0, or 1 when a step fails.
`stop with the error "text" and 3` ends it with exit 3. The whole of `examples/tools/sum-bytes.neno`:

```
when the program starts
  read the bytes of the file "input.bin" as data
  remember 0 as total
  for each b in the data
    calculate the total plus the b as total
  write the total to the file "sum.txt"
```

From `examples/games/life.neno`, with the command line (`life -- 5`; what follows `--` is for `the argument N`, counted from 1):

```
when the program starts
  remember the argument 1 as rounds
  if the rounds is missing, remember 4 as rounds
```

A program with both a start block and a `serve on port` sentence runs the block first, then serves. A name made at program level
(outside every block), a `remember` or a `make a buffer`, is shared by every handler and phrase; for a server it starts fresh on
every request, so a count that must survive between requests goes in a table.

## Your own phrases and plugins

`define` names a phrase with at least one parameter, `give back` gives its result and `do` calls it. From
`examples/games/life.neno`:

```
define "cell" taking x and y
  # the cell at x, y with both wrapped onto the board
  calculate the x plus the wide as x
  calculate the x remainder the wide as x
  calculate the y plus the high as y
  calculate the y remainder the high as y
  calculate the y times the wide as spot
  calculate the spot plus the x as spot
  give back the byte at the spot of board
```

```
do "cell" with the cx and the cy as alive
```

- A phrase cannot call itself, directly or through another. Calls nest at most 64 deep, and a program has at most 256 phrases.
- Names a phrase sets belong to that call; the caller's name of the same spelling is unchanged. A buffer passed to a phrase is the
  same buffer, so bytes the phrase puts into it stay.
- A phrase that ends without `give back` gives none.

`use the NAME plugin` puts the blocks of a plain Neno file in place of the line. The file is `plugins/NAME.neno` next to the
program, or in `~/.neno/plugins/`. It holds `define` and `when the program starts` blocks only, and plugins do not use other
plugins. The lock file pins its sha256: when the plugin changes, the build stops until you accept the change
(`docs/compatibility.md`, `docs/errors.md`).

The sentence `add a row to T with F as V and G as W` adds a row from held values. From `examples/games/tictactoe.neno`:

```
add a row to games with cells as "---------", status as "playing" and moves as 0
```

## Words that cannot be names

The words of the language cannot be the name of a table, a field, a held value or a parameter. The list is in
`docs/reference.md`.

## How a line is read

In Neno 0.1 (the model + runtime edition) the compiler is a small model that reads one line at a
time and writes the short piece of machine code that calls Neno's runtime for that line, in the right
order. The runtime (HTTP, JSON, database, passwords, settings) is C and is the same in every
program, and the shell links it in with your C compiler. The shell around the model splits your file,
names your text for the model so it never has to copy a string, and checks every answer before it
places the pieces and links them. A long condition chain or a wide table is read in pieces, and the shell adds the small joining chunks between them.

Each line is its own unit, so a block or a string can be as long as you need. A line that is too long
for the model's reading window gets a message that offers to split it.

What the runtime adds to every program, so you do not write it: each table gets an `id` column
(1, 2, 3, never reused), and every reply carries `Content-Length` and `Connection: close`, plus a
`Content-Type` except on 204 and 304. A served file also carries `X-Content-Type-Options: nosniff` and
a `Cache-Control` header.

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
