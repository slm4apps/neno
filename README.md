<img src="docs/img/banner.svg" alt="Neno: a programming language for backend servers that reads like English. A small model is the compiler." width="800">

# Neno

**Backend servers written in plain English. A small model is the compiler.**

- **Reads like English.** You describe routes, tables and replies in sentences.
- **A model compiles it.** About half a million parameters. It reads each line and writes the machine code.
- **One file out.** A native executable that serves HTTP directly, with the page and the API inside it.
- **Tools too.** Programs that run once can read and write files, loop, count bytes and call your own phrases.

```
serve on port 8080

serve the files in "public"

there is a table todos with title, done as true or false defaulting to false, created as a time

when someone GETs /api/todos
  find all the todos in todos
  reply with the todos as JSON

when someone POSTs /api/todos
  the body must have a title
  add it to todos
  reply 201 with the new todo as JSON
```

Neno is Swahili for "word".

## Install

You do not need to clone this repository. One command installs Neno:

```
curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
```

On Windows, in PowerShell:

```
irm https://raw.githubusercontent.com/slm4apps/neno/main/install.ps1 | iex
```

| | macOS | Linux | Windows 11 |
|---|---|---|---|
| Machine | Apple silicon | x86-64 or arm64 | x86-64 |
| You need | the C compiler (`xcode-select --install`) | `curl`, `tar` and `xz` | PowerShell |
| Programs it builds | macOS, Android (`--target android-arm64`) | Linux arm64 (`--target linux-arm64`) | Linux arm64 (`--target linux-arm64`) |
| `neno run` starts them | on the Mac | on arm64 directly, on x86-64 through the bundled `qemu-aarch64` | copy the program to an arm64 Linux machine or a phone |

The installer asks nothing. It puts `neno` on your PATH, the model in `~/.neno` and examples in
`~/.neno/examples`.

Open a new terminal window, then build the example and run it for 15 seconds:

```
neno run --time 15 ~/.neno/examples/hello.neno
```

In a second terminal window, while it runs:

```
curl http://127.0.0.1:8080/
```

It answers `Hello, world`. `neno build ~/.neno/examples/hello.neno` writes the program `hello` in the
folder you are in, and you start it with `./hello`. `neno new my-app` creates a folder `my-app/` with a small
working app of your own (a page, a table and two routes); `cd my-app`, then `neno run app.neno`. `neno help` lists
everything `neno` can do.

<details>
<summary>Other ways to install</summary>

Build from a clone (needs Rust):

```
git clone https://github.com/slm4apps/neno
cd neno
./install.sh
```

`./install.sh --model PATH/TO/MODEL.nmw` installs a model file you give it. Otherwise the installer
downloads `neno.nmw` from [huggingface.co/slm4apps/Neno](https://huggingface.co/slm4apps/Neno) (tag v0.1.1)
and checks its sha256.

Other settings:

| Setting | Effect |
|---|---|
| `NENO_HOME` | install folder instead of `~/.neno` |
| `NENO_NO_MODIFY_PATH=1` | leave your shell files alone |
| `NENO_MODEL` | model file for one command |
| `--model PATH` | model file for one command (`neno build`, `neno run`) |

[`tools/release/bundle.sh`](tools/release/bundle.sh) builds the bundle the one-line command downloads (`bundle.sh 0.1.1 linux-arm64` for another machine).

To remove Neno (on Windows set `$env:NENO_UNINSTALL=1` and run the install command again):

```
curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh -s -- --uninstall
```

From a clone: `./install.sh --uninstall`. It removes the link, the install in `~/.neno` (your model
file too) and the PATH line it added.

</details>

## How it works

You write English lines. The model writes the machine code for each line, and the tool checks it and puts the pieces together into one program.

<img src="docs/img/how-it-works.svg" alt="Five steps from English to a program: your English lines, the shell splits the source and names your texts, the model writes the code for each line, the shell checks, places and links it, one native program." width="800">

This is a build of [`examples/hello.neno`](examples/hello.neno), line by line:

<img src="docs/img/build.svg" alt="A build of examples/hello.neno: three source lines on the left, the line the tool prints for each, and the bytes the model wrote on the right." width="800">

## What you can build

- Routes, JSON replies, path and query parameters, validation of request bodies.
- Tables in SQLite: add, find, update and delete rows. Every table has an `id` column.
- Sign up and login with hashed passwords and signed tokens.
- A folder of static files served by the same program, so a web page and its API come out of one file.
- `neno build app.neno` writes a native executable for the machine you are on (a Mac, or Linux arm64 on Linux),
  or for Android with `--target android-arm64`.
- `neno run app.neno` builds and runs the program in a sandbox.
- The same source, lock file, model and shell version give the same code for each statement.
- Programs that run once and exit (`when the program starts`): tools that read and write files, take command line arguments and stop with an error code.
- Values and arithmetic (`remember`, `calculate`), loops (`for each`, at most `NENO_MAX_LOOP` passes) and buffers of bytes.
- Your own phrases (`define`, `do`, `give back`) and plugins written in Neno (`use the NAME plugin`, pinned by hash in the lock file).
- Five example apps with web pages live in [`examples/`](examples/): todo, notes, shortener, pet store and blog. Three games and two tools are there too.

## Results

The release gate builds freshly generated held-out blocks and compares each one with a reference. With the model:
5,600 of 5,600 blocks exact, 0 caught, 0 same, 0 silent. The method and the tables are in [`docs/safety.md`](docs/safety.md).

On eight held-out sets of lines (400 lines each, never seen in training), the model wrote 3,187 of 3,200 (99.6%).

<img src="docs/img/gate-result.svg" alt="Release gate result: 5,600 blocks, 5,600 exact, 0 caught, 0 same, 0 silent." width="800">

## Small and fast

A built program is a 1.22 MB file with SQLite inside. It serves about 1,000 requests a second, idles at about 4.2 MB and answers about 120 ms after it starts, measured on one phone (Samsung Galaxy A54, 18 December 2026, with the load tool running on the same phone).

<img src="docs/img/speed.svg" alt="Four figures for a built Neno program on one phone: binary 1.22 MB with SQLite compiled in, idle memory about 4.2 MB, about 1,000 read requests a second, start to first answer about 120 ms." width="800">

On the same phone, in the same session, a Neno link shortener answered look-ups about six times as fast as the same shortener written with Flask (about 1,000 to 1,100 requests a second against about 160).

Next to servers written in other languages on the same phone (measured in an earlier session; those servers have not changed since), Neno serves about as many requests a second as Rust and Go, about three times Express and eight times Flask.

<img src="docs/img/compare.svg" alt="Requests a second on the same phone. Look-ups that miss, 16 clients: Neno 1,705, Rust 1,602, Go 1,385, Express 527, Flask 209. Look-ups that hit, 64 clients: Rust 2,006, Go 1,954, Neno 1,613, Express 485, Flask 197." width="800">

All the numbers: [`docs/benchmarks.md`](docs/benchmarks.md).

## Going live

[`docs/production.md`](docs/production.md) is the checklist for putting a program on the internet, and [`docs/settings.md`](docs/settings.md)
lists every setting and its default.

## Settings

A built program reads these environment variables once at startup. Every setting and its default is in [`docs/settings.md`](docs/settings.md).

| Setting | Default | What it sets |
|---|---|---|
| `NENO_MAX_BODY` | 1048576 | request body bytes (413) |
| `NENO_MAX_HEADER_BYTES` | 16384 | request line plus headers, bytes (431) |
| `NENO_MAX_HEADERS` | 128 | number of request headers (431) |
| `NENO_MAX_URL` | 2048 | request path and query, bytes (414) |
| `NENO_MAX_PARAMS` | 32 | `:name` parameters in one route |
| `NENO_MAX_REPLY_HEADER_BYTES` | 2048 | reply headers a handler sets, bytes together |
| `NENO_MAX_ROWS` | no cap | rows one `find all` returns |
| `NENO_BACKLOG` | 128 | connections waiting to be accepted |
| `NENO_TIMEOUT_SECS` | 5 | read and write time per client socket |
| `NENO_BIND` | 0.0.0.0 | IPv4 address to listen on |
| `NENO_TOKEN_DAYS` | 30 | life of a signed token |
| `NENO_MAX_SECRET` | 64 | bytes of `NENO_SECRET` that are used |
| `NENO_PBKDF_ITERATIONS` | 10000 | password hashing rounds for new hashes |
| `NENO_MAX_CORS_ORIGIN` | 256 | bytes of the allowed origin |
| `NENO_DB_BUSY_MS` | 2000 | wait for a database lock |
| `NENO_MAX_STACK` | 16 | values a handler holds at once |
| `NENO_MAX_HELD` | 24 | names held per request |
| `NENO_MAX_JSON_VALUES` | 256 | JSON values remembered per request |
| `NENO_MAX_BEFORES` | 256 | `before` rules in one program |
| `NENO_FILES` | `.` | folder the file sentences work in |
| `NENO_MAX_BUFFER` | 67108864 | bytes in one buffer |
| `NENO_MAX_LOOP` | 16777216 | passes of one `for each` |

`NENO_DB` sets the database file and `NENO_SECRET` the token key.

## Roadmap

Neno has variables, loops, bytes and files, programs that run once, your own phrases and plugins, for tools as well as servers.
Next, the model writes the whole program and the language gets open-ended loops (`repeat while`).

![Neno roadmap](docs/img/roadmap.svg)

Details in [ROADMAP.md](ROADMAP.md), history in [CHANGELOG.md](CHANGELOG.md).

## Tests

`make test` runs the Rust tests (`cargo test` in [`shell/`](shell/)).

## Documentation

- [`docs/language-guide.md`](docs/language-guide.md): a tour of the language, with examples that build.
- [`docs/reference.md`](docs/reference.md): every command, flag, exit code and `NENO_*` setting.
- [`docs/errors.md`](docs/errors.md): the three kinds of answer the compiler gives, with real examples.
- [`docs/safety.md`](docs/safety.md): how Neno is tested, and the results.
- [`docs/production.md`](docs/production.md): running a Neno server for real (secret, bind address, TLS, database durability).
- [`docs/settings.md`](docs/settings.md): every setting and its default.
- [`docs/faq.md`](docs/faq.md): why a model and not a normal compiler, and other questions.
- [`docs/compatibility.md`](docs/compatibility.md): the two version tracks (0.1.x and 0.2), what is pinned, and how to move between them.
- [`llms.txt`](llms.txt) and [`AGENTS.md`](AGENTS.md): short notes for coding agents that meet a `.neno` file.
- [`SECURITY.md`](SECURITY.md), [`CONTRIBUTING.md`](CONTRIBUTING.md), [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md).

## Licence

Code and model weights: Apache-2.0. The C runtime in [`runtime/`](runtime/): MIT-0. Programs you build with Neno are yours. See `LICENSE` and [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
