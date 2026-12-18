# Tutorials

Short, recorded walk-throughs. Every command and every line of output in the pictures comes from a real run,
nothing is typed in by hand. Each tutorial is an animated picture (it plays inline here), a small video you can
pause, and the same steps as text you can copy.

| Tutorial | What you do | Picture | Video |
|---|---|---|---|
| [Hello world](#1-hello-world-from-install-to-a-first-program) | install Neno, write a three-line server, build it, run it, ask it | [hello.gif](hello.gif) | [hello.mp4](hello.mp4) |
| [A to-do list API](#2-a-to-do-list-api) | a table and four routes, built into one program, called with curl | [todo.gif](todo.gif) | [todo.mp4](todo.mp4) |

The tutorials show Neno 0.1.0 on macOS (Apple silicon). On Linux the install command is the same.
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
