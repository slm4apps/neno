# Roadmap

Neno is a language for backend servers that reads like English, and its compiler is a small model. The goal of
the 0.x line: you write what the server should do, and the model writes the whole program.

How it moves:
- The language is **extended, never changed**: a program that builds today builds on every later version, with one exception: a word the language starts to use can no longer be a name. 0.1.1 reserves ten (listed in [docs/compatibility.md](docs/compatibility.md)).
- The model stays **small** (about half a million parameters). A new version is the same size, trained on more.
- Every version passes the same **gate** before release: thousands of programs compiled and compared byte for
  byte with the reference, and the numbers are published.

![Neno roadmap: 0.1 and 0.1.1 released, 0.2 the model writes the whole program, then more chips](docs/img/roadmap.svg)

## By version

| Area | 0.1 (released) | 0.1.1 (released) | 0.2 | After 0.2 |
|---|---|---|---|---|
| **Who writes the program** | the model writes the code for every line; a small C runtime is linked in | | the model writes the whole program | |
| **Language** | routes, typed tables, find / add / change / remove, conditions, text, JSON replies, files | variables, `calculate`, lists with `for each`, bytes and files, `define` for your own phrases | `repeat while`, exact decimals, `fits the pattern` | |
| **Serving** | one program, one file, answers about 0.1 s after it starts | | event loop and keep-alive (`NENO_KEEPALIVE_SECS`) | |
| **Data** | SQLite inside the program | | Neno's own store as the default storage plugin, with import from a 0.1 database | more storage plugins |
| **Security** | password hashing, signed tokens, `before` rules, CORS | | the same, written by the model | |
| **Plugins** | | `use the NAME plugin`, plugins written in Neno | `use the mail plugin`, `do "NAME" with ...`, every plugin pinned by hash | plugins written by the model |
| **Where you build** | macOS on Apple silicon, Linux (x86-64, arm64), Windows 11 | | | |
| **Where programs run** | macOS arm64, Linux arm64, Android arm64 | x86-64: a first translator written in Neno, checked on two test units | | x86-64 written by the model |
| **Tools** | `neno build`, `run`, `dev`, `neno new` to start a project, one-line install on every system, sandboxed `run` | | | the `neno` tool itself written in Neno |

A blank cell means the level of the column before it carries on.

## 0.1 (released)

The first release: a 2 MB model file (504,704 parameters) and programs of about 1.3 MB with the database inside.
Results are in [docs/safety.md](docs/safety.md) and [docs/benchmarks.md](docs/benchmarks.md).

## 0.1.1 (released)

The language grows enough to write tools and plugins in Neno itself: variables, `calculate`, lists with
`for each`, bytes and files, programs that run once, `define` for your own phrases, and plugins written in
Neno. The model is still 504,704 parameters. Examples: three games and two tools in [examples/](examples/), one of them a
translator that turns a built program into one for x86-64 chips (checked on two test units so far).

## 0.2

The model-only edition. The model writes the whole program: sockets, HTTP, JSON, crypto and storage as well as
your lines. The language gets `repeat while` and exact decimals, and plugins are pinned by hash.
Programs written for 0.1 build on 0.2; [docs/compatibility.md](docs/compatibility.md) describes the two tracks.

## After 0.2

- x86-64 programs written by the model directly.
- The `neno` tool written in Neno.
- More plugins: mail, queues, other databases.

History is in [CHANGELOG.md](CHANGELOG.md).
