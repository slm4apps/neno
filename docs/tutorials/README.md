# Tutorials

Short, recorded walk-throughs. Every command and every line of output in the pictures comes from a real run,
nothing is typed in by hand. Each tutorial is an animated picture (it plays inline here), a small video you can
pause, and the same steps as text you can copy.

| Tutorial | What you do | Picture | Video |
|---|---|---|---|
| [Hello world](#1-hello-world-from-install-to-a-first-program) | install Neno, write a three-line server, build it, run it, ask it | [hello.gif](hello.gif) | [hello.mp4](hello.mp4) |
| [A to-do list API](#2-a-to-do-list-api) | a table and four routes, built into one program, called with curl | [todo.gif](todo.gif) | [todo.mp4](todo.mp4) |
| [Checking what people send](#3-checking-what-people-send) | a signup route with plain checks: 400, 422, 201, and a saved list | [signup.gif](signup.gif) | [signup.mp4](signup.mp4) |
| [A link shortener](#4-a-link-shortener) | a random code, a redirect and a visit counter | [shortener.gif](shortener.gif) | [shortener.mp4](shortener.mp4) |
| [When a line is not clear](#5-when-a-line-is-not-clear) | what the build says about a loose line, and how to fix it | [unclear.gif](unclear.gif) | [unclear.mp4](unclear.mp4) |

The recordings show Neno 0.1.0 (first two) and 0.1.1 (the others) on macOS (Apple silicon). Neno 0.2.2 installs on a Mac with Apple silicon and on Linux (arm64 and x86-64) with the same command; on Windows, use WSL (Ubuntu). The program files in the folders here build with 0.2.0, and the commands and messages are the same, except step 5 of the last tutorial (marked there).
Neno and its model are also on Hugging Face: [huggingface.co/slm4apps/Neno](https://huggingface.co/slm4apps/Neno).
More tutorials are on the way.

## 1. Hello world, from install to a first program

![Install Neno, write hello.neno, build it, run it and ask it with curl](hello.gif)

[Watch it as a video (hello.mp4)](hello.mp4)

**1. Install.** One command. It asks nothing and needs no admin rights.

```
curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
```

**2. Check it works.** Open a new terminal window, then:

```
neno --version
```

**3. Make a folder.** A program is one plain text file.

```
mkdir neno-hello && cd neno-hello
```

**4. Write `hello.neno`.** Plain English: a port, and what a visit to `/` answers.

```
cat > hello.neno <<'EOF'
# Hello world: the smallest Neno server.

# The port the server listens on.
serve on port 8080

# A visit to / answers with plain text.
when someone GETs /
  reply with "Hello, world"
EOF
```

**5. Build it.** The model reads each line of English and writes its machine code. The tool checks every answer
and links one program.

```
neno build hello.neno
ls -l hello
```

The recorded run built in 1.8 s and the program `hello` is 109,640 bytes. Yours will differ a little.

**6. Run it.** The program is the server.

```
./hello
```

**7. Ask it.** In a second terminal window:

```
curl -i http://127.0.0.1:8080/
```

It answers `200 OK` and `Hello, world`. Stop the server with Ctrl-C in the first window.

## 2. A to-do list API

![Write todo.neno, build it, run it, then add, list, update and delete a todo with curl](todo.gif)

[Watch it as a video (todo.mp4)](todo.mp4)

You need Neno installed (step 1 of the first tutorial).

**1. Write `todo.neno`.** A table and four routes. Each paragraph is one route.

```
mkdir neno-todo && cd neno-todo
cat > todo.neno <<'EOF'
serve on port 8080

there is a table todos with title, done as true or false defaulting to false, created as a time

when someone GETs /api/todos
  find all the todos in todos
  reply with the todos as JSON

when someone POSTs /api/todos
  the body must have a title
  add it to todos
  reply 201 with the new todo as JSON

when someone PUTs /api/todos/:id
  find the todo in todos whose id is the id in the path
  if there is none, reply 404 with "not found"
  update the todo with it
  reply with the todo as JSON

when someone DELETEs /api/todos/:id
  find the todo in todos whose id is the id in the path
  if there is none, reply 404 with "not found"
  remove the todo
  reply 204
EOF
```

**2. Build it.**

```
neno build todo.neno
ls -l todo
```

The recorded run built in 2.0 s and the program `todo` is 110,776 bytes, with SQLite inside.

**3. Run it.** The database file is created next to the program.

```
./todo
```

**4. Add a todo.** In a second terminal window. The server answers `201 Created` and the new row.

```
curl -i -X POST http://127.0.0.1:8080/api/todos \
  -H 'Content-Type: application/json' \
  -d '{"title":"Buy milk"}'
```

**5. List the todos.**

```
curl -s http://127.0.0.1:8080/api/todos
```

**6. Mark it done.**

```
curl -s -X PUT http://127.0.0.1:8080/api/todos/1 \
  -H 'Content-Type: application/json' \
  -d '{"done":true}'
```

**7. Delete it, then ask for one that is not there.** The first answers `204 No Content`, the second `404 Not Found`.

```
curl -i -X DELETE http://127.0.0.1:8080/api/todos/1
curl -i -X DELETE http://127.0.0.1:8080/api/todos/99
```

Stop the server with Ctrl-C.

## 3. Checking what people send

![Write signup.neno, build it, run it, then send a signup with a field missing, an age too low and a good one](signup.gif)

[Watch it as a video (signup.mp4)](signup.mp4)

You need Neno installed (step 1 of the first tutorial). The source is also in [signup/signup.neno](signup/signup.neno).

**1. Write `signup.neno`.** A table, a route that checks the request line by line, and a route that lists what was saved.

```
mkdir neno-signup && cd neno-signup
cat > signup.neno <<'EOF'
serve on port 8080

there is a table members with name, email, age as a number

when someone POSTs /signup
  the body must have a name and an email
  if the name in the body is empty, reply 400 with "name is empty"
  if the age in the body is less than 18, reply 422 with the error "must be 18 or over" for "age"
  add it to members
  reply 201 with the new member as JSON

when someone GETs /members
  find all the members in members
  reply with the members as JSON
EOF
```

**2. Build it and run it.**

```
neno build signup.neno
./signup
```

The recorded run built in 1.2 s.

**3. Leave out the email.** In a second terminal window. The answer is `400 Bad Request` and `missing field: email`.

```
curl -i -X POST http://127.0.0.1:8080/signup \
  -H 'Content-Type: application/json' \
  -d '{"name":"Ada"}'
```

**4. Send an age that is too low.** The answer is `422 Unprocessable Entity`, with the error filed under `age`:
`{"errors":{"age":["must be 18 or over"]}}`.

```
curl -i -X POST http://127.0.0.1:8080/signup \
  -H 'Content-Type: application/json' \
  -d '{"name":"Ada","email":"ada@example.com","age":15}'
```

**5. Send a good signup.** The answer is `201 Created` and the saved row.

```
curl -i -X POST http://127.0.0.1:8080/signup \
  -H 'Content-Type: application/json' \
  -d '{"name":"Ada","email":"ada@example.com","age":36}'
```

**6. Read the list back.** Only the good signup is there.

```
curl -s http://127.0.0.1:8080/members
```

Stop the server with Ctrl-C.

## 4. A link shortener

![Write links.neno, build it, run it, shorten a link, follow it twice and see two hits](shortener.gif)

[Watch it as a video (shortener.mp4)](shortener.mp4)

You need Neno installed (step 1 of the first tutorial). The source is also in [shortener/links.neno](shortener/links.neno).

**1. Write `links.neno`.** A table, one route to list, one to shorten, one to follow. The program makes the code itself.

```
mkdir neno-links && cd neno-links
cat > links.neno <<'EOF'
serve on port 8080

there is a table links with code as unique, url, hits as a number defaulting to 0, created as a time

when someone GETs /api/links
  find all the links in links
  reply with the links as JSON

when someone POSTs /api/links
  the body must have a url
  if the url in the body starts with "http"
    add it to links
    make a random code of 6 characters as code
    set code of the new link to the code
    reply 201 with the new link as JSON
  otherwise reply 422 with the error "must start with http" for "url"

when someone GETs /go/:code
  find the link in links whose code is the code in the path
  if there is none, reply 404 with "no such link"
  increase hits of the link by 1
  redirect to the url of the link
EOF
```

**2. Build it and run it.**

```
neno build links.neno
./links
```

The recorded run built in 1.3 s.

**3. Shorten a link.** In a second terminal window. The answer is the new row, with a random six letter code (yours will differ).

```
curl -s -X POST http://127.0.0.1:8080/api/links \
  -H 'Content-Type: application/json' \
  -d '{"url":"https://example.com/a/very/long/address"}'
```

**4. Follow the short link.** The first line reads the code from the list. The answer is `302 Found` with a `Location` line that holds the long address.

```
code=$(curl -s http://127.0.0.1:8080/api/links | sed 's/.*"code":"\([^"]*\)".*/\1/')
curl -si http://127.0.0.1:8080/go/$code | head -4
```

**5. Count the visits.** Follow it once more, then read the list: it says `"hits":2`.

```
curl -s -o /dev/null http://127.0.0.1:8080/go/$code
curl -s http://127.0.0.1:8080/api/links
```

**6. Try a bad address, and a code that is not there.** The first answers `422` with `must start with http`, the second `404 Not Found`.

```
curl -s -X POST http://127.0.0.1:8080/api/links \
  -H 'Content-Type: application/json' \
  -d '{"url":"ftp://example.com"}'
curl -i http://127.0.0.1:8080/go/nothere
```

Stop the server with Ctrl-C.

## 5. When a line is not clear

![Build a file with two loose lines, read what the tool says, fix them, and build again](unclear.gif)

[Watch it as a video (unclear.mp4)](unclear.mp4)

You need Neno installed (step 1 of the first tutorial). The loose file is [unclear/loose.neno](unclear/loose.neno), the fixed one is [unclear/hello.neno](unclear/hello.neno).

When the tool flags an uncertain reading, the build stops, says which line needs attention, and builds nothing. A line can also be accepted as a reading you did not intend, so use the documented wording for routes and replies.

**1. Write a file with two loose lines.** Line 4 says `respond`, line 6 says `visits`.

```
mkdir neno-fix && cd neno-fix
cat > hello.neno <<'EOF'
serve on port 8080

when someone GETs /hello
  respond "hi"

when someone visits /about
  reply with "About us"
EOF
```

**2. Build it.** The exit code is 1. The tool asks about line 4 (`I am not sure I read this line right`). In this example it reads `visits` on line 6 as `GETs` without asking.

```
neno build hello.neno
```

**3. Make the route explicit.** A route uses an HTTP method, so change line 6 to
`when someone GETs /about` and build again. The tool still asks about line 4.

**4. Say the loose line clearly.** Change line 4 from `respond "hi"` to `reply with "hi"` and build again. Now it builds.

```
neno build hello.neno
./hello
```

In a second terminal window, `curl -i http://127.0.0.1:8080/hello` answers `200 OK` and `hi`. Stop the server with Ctrl-C.

**5. Or keep the line as it was read.** If a line is what you meant, add `--yes`. The tool builds, and writes the
choice into a `.neno.lock` file next to the source, so it does not ask about that line again with the same model.
In 0.2.0 this works only when the model wrote known code for the line. For `respond "hi"` it did not, so 0.2.0 says
`I could not understand this line` and builds nothing: say it clearly instead, as in step 4. (The recording shows 0.1.1,
which kept it.)

The same messages, and what to do about each, are in [docs/errors.md](../errors.md).
