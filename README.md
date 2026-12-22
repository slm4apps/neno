<img src="docs/img/banner.svg" alt="Neno: English in, native binary out. A small model writes the machine code." width="800">

# Neno

**Neno is a language for backend servers that reads like English, compiled straight to a native binary by a model of about half a million parameters.**

- **Reads like English.** You describe routes, tables and replies in sentences.
- **A model compiles it.** It writes the machine code for each line, and the routines underneath.
- **One file out.** A native executable that serves HTTP directly: the API, and your web page from a folder next to it.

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

[Join the SLM4Apps Discord](https://discord.gg/7276hzrYS) to ask about Neno and share what you're building.

## Install

You do not need to clone this repository. One command installs Neno:

```
curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
```

Neno 0.2.2 has bundles for a Mac with Apple silicon, for Linux on arm64 and for Linux on x86-64. The installer needs
`curl` (or `wget`), `tar`, and `shasum` or `sha256sum`; on Linux the sandbox also needs `perl` or `timeout`. No C
compiler and no Rust. On Windows, run it inside WSL (Ubuntu) and use the same command there.

The installer asks nothing and needs no admin rights. It downloads the bundle for your system from the
GitHub release and the model (about 2 MB) from
[Hugging Face](https://huggingface.co/slm4apps/Neno), and checks the sha256 of both. It puts `neno`, the
sandbox tools, the examples and the model in `~/.neno/versions/0.2.2/`, makes that the active version, links `neno` into
`~/.local/bin` and adds that folder to your PATH (one line in `~/.zshrc`, `~/.bash_profile` or `~/.bashrc`).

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
working app (`app.neno`, a page in `public/`, a README and a `.gitignore`). `neno help` prints the general usage; [`docs/reference.md`](docs/reference.md) covers every command, the diagnostic ones included.

`neno run` runs the program with a time limit. On Linux it makes everything read-only except the
scratch folder when `bwrap` (bubblewrap) is installed and allowed; without it only the time limit and
the scratch folder apply, and the network is not restricted. `neno help` says the same.

### Updates and versions

Versions sit side by side, so an update never takes away the one you have. `neno update` installs the latest release beside the
others (checking the sha256 of the download against the release's `SHA256SUMS`), switches to it and prints what changed. Nothing updates by itself; after a build,
at most once a day, one line tells you when a newer release exists (`NENO_UPDATE_CHECK=off` turns it off).

```
neno update              # latest release
neno update --to 0.2.0   # a given version
neno versions            # installed and available
neno use 0.2.0           # switch to an installed version
neno remove 0.2.0        # delete one (not the active one)
```

A project is pinned to the Neno version and model of its first build (the first line of `app.neno.lock`), so it keeps
building with that version after you update: `neno build app.neno --repin` moves the pin on purpose (`docs/reference.md`, "Lock files"). To install a given version straight away, for example the older 0.2.1:
`curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh -s -- --version 0.2.1`.
What is supported and for how long: [`docs/support.md`](docs/support.md).

<details>
<summary>Other ways to install</summary>

Install from a clone (needs a `neno` program built by Neno: `--shell-archive FILE.tar.gz`, or `NENO_RELEASE_DIR`, the folder `tools/release/build.neno` writes):

```
git clone https://github.com/slm4apps/neno
cd neno
./install.sh
```

`./install.sh --model PATH/TO/MODEL.nmw` installs a model file you give it. Otherwise the installer
downloads `neno.nmw` from [huggingface.co/slm4apps/Neno](https://huggingface.co/slm4apps/Neno) (tag v0.2.2)
and checks its sha256.

Other settings:

| Setting | Effect |
|---|---|
| `NENO_HOME` | install folder instead of `~/.neno` |
| `NENO_VERSION` | install this version (the same as `--version X.Y.Z`) |
| `NENO_UPDATE_CHECK=off` | no "newer release" line after a build |
| `NENO_NO_MODIFY_PATH=1` | leave your shell files alone |
| `NENO_MODEL` | model file for one command |
| `--model PATH` | model file for one command (`neno build`, `neno run`) |

[`tools/release/bundle.sh`](tools/release/bundle.sh) builds the bundle of each system that the one-line command downloads (`neno-0.2.2-linux-arm64.tar.gz`, `neno-0.2.2-linux-x86_64.tar.gz`, `neno-0.2.2-macos-arm64.tar.gz`).

To remove Neno:

```
curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh -s -- --uninstall
```

From a clone: `./install.sh --uninstall`. It removes the link, every version in `~/.neno` (your model
file too) and the PATH line it added.

</details>

## How it works

You write English lines. The model writes the machine code of every line. The server, JSON, storage, login and the linker are Neno plugins, built together with yours. The shell reads your source, names your strings, places them and links.

<img src="docs/img/how-it-works.svg" alt="Five steps from English to a program: your English lines, the shell splits the source and names your texts, the model writes the code for each line, the shell checks, places and links it, one native program." width="800">

This is a build of [`examples/hello.neno`](examples/hello.neno), line by line:

<img src="docs/img/build.svg" alt="A build of examples/hello.neno: three source lines on the left, the line the tool prints for each, and the bytes the model wrote on the right." width="800">

One source builds into a native executable for each target. The language and the model are the same everywhere: the model selects the instruction groups, and the linker places them, adds the system calls of the target and writes the executable:

<img src="docs/img/platforms.svg" alt="One Neno program on three platforms: your English, the model writes the machine code, one list of operations; then Linux on ARM, macOS on Apple silicon and Linux on x86-64 each add their own system calls and program file." width="800">

## What you can build

- Routes, JSON replies, path and query parameters, validation of request bodies.
- Tables: add, find, update and delete rows. Every table has an `id` column. Persistent tables share one append-only data file, `NENO_DB`.
- Sign up and login with hashed passwords and signed tokens.
- A folder of static files served by the same program, so a web page and its API run from one server.
- Loops and values: `repeat while`, `for each X in the LIST`, `remember V as NAME`, tables `kept in memory`, and your own phrases with `define`, `give back` and `do`. Neno is Turing complete.
- Exact decimals: `divided by`, `remainder` and `round V to N decimals as NAME`.
- Plugins written in Neno: `use the NAME plugin`.
- `neno build app.neno` writes a native program for this machine (Linux on arm64 or x86-64, macOS on Apple silicon);
  `--target linux-arm64`, `--target linux-x86_64` or `--target macos-arm64` picks another one. Every target, and how its
  program is made: [`docs/targets.md`](docs/targets.md).
- `neno run app.neno` builds and runs the program on this machine, with a time limit.
- `neno test` runs your `*.test.neno` files.
- The same source, lock file, model and shell version give the same code for each statement.
- Five example apps with web pages live in [`examples/`](examples/): todo, notes, shortener, pet store and blog.

## Results

The model weights are unchanged since Neno 0.2.0. Neno 0.2.0 scored 1,800 of 1,800 exact on its gate of freshly
generated held-out blocks, each compared with a reference. For 0.2.2 the release checks classify the shipped examples and
run the check assigned to each. The method and the tables are in [`docs/safety.md`](docs/safety.md).

<img src="docs/img/gate-result.svg" alt="Release gate result of the Neno 0.2.0 model weights: 1,800 held-out blocks, 1,800 exact." width="800">

## Phone benchmarks

Measured with Neno 0.1 on a mid-range Android phone (three example servers, a list of 10 rows, `wrk` on the same phone): a built program served about 1,750 requests a second, idled at about 0.7 MB and answered 51 to 101 ms after it started.

<img src="docs/img/speed.svg" alt="Four figures measured with Neno 0.1 for a built program on one phone: binary 918 KB, idle memory about 0.7 MB, about 1,750 read requests a second, start to first answer 51 to 101 ms." width="800">

Next to servers written in other languages on the same phone (Neno 0.1, one link shortener built five ways), Neno served about as many requests a second as Rust and Go, about three times Express and eight times Flask.

<img src="docs/img/compare.svg" alt="Requests a second, measured with Neno 0.1 on one phone. Look-ups that miss, 16 clients: Neno 1,705, Rust 1,602, Go 1,385, Express 527, Flask 209. Look-ups that hit, 64 clients: Rust 2,006, Go 1,954, Neno 1,613, Express 485, Flask 197." width="800">

All the numbers, with the device and the jobs: [`docs/benchmarks.md`](docs/benchmarks.md).

## Going live

[`docs/production.md`](docs/production.md) is the checklist for putting a program on the internet, and [`docs/settings.md`](docs/settings.md)
lists every setting and its default.

## Settings

A built program reads these environment variables once at startup. Every setting and its default is in [`docs/settings.md`](docs/settings.md).

| Setting | Default | What it sets |
|---|---|---|
| `NENO_PORT` | the port in the source | port to listen on |
| `NENO_HOST` | 0.0.0.0 | address to listen on |
| `NENO_DB` | `store.log` in the folder you start it in | the data file |
| `NENO_FILES` | the folder you start it in | folder for the files the program reads |
| `NENO_SECRET` | random for each run | the token key (the first 64 bytes are used) |
| `NENO_TOKEN_DAYS` | 30 | life of a signed token |
| `NENO_PBKDF_ITERATIONS` | 10000 | password hashing rounds for new hashes |

## How it got here

<img src="docs/img/evolution.svg" alt="Neno release by release: orange is Neno source built by the model, grey is another language. 0.1: model and a C library. 0.2.0: model and plugins written in Neno. 0.2.1: Neno builds Neno." width="800">

Neno grew in three steps. In the first release the model wrote the logic of each line, and a C library did the work under it. In the next, the model wrote the whole program: the server, JSON, storage and login became plugins written in Neno, compiled like your own lines. In the latest, the build tool itself is written in Neno and built by Neno. The model stayed the same size throughout.

## Roadmap

Neno grows by small releases, and the language is extended rather than changed. Today Windows runs Neno through WSL.

![Neno roadmap](docs/img/roadmap.svg)

What ships in which version is in [ROADMAP.md](ROADMAP.md), the one place for the plan. History is in [CHANGELOG.md](CHANGELOG.md).

## Tests

`make test` runs the Neno tests (`neno test` over [`tests/`](tests/) and [`plugins/`](plugins/)); it needs a `neno` program: `NENO=...`, or `NENO_RELEASE_DIR` (see `tests/run.sh`).

## Documentation

- [`docs/language-guide.md`](docs/language-guide.md): a tour of the language, with examples that build.
- [`docs/reference.md`](docs/reference.md): every command, flag and exit code. Environment variables are in [`docs/settings.md`](docs/settings.md).
- [`docs/errors.md`](docs/errors.md): the three kinds of answer the compiler gives, with real examples.
- [`docs/safety.md`](docs/safety.md): how Neno is tested, and the results.
- [`docs/production.md`](docs/production.md): running a Neno server for real (secret, bind address, TLS, database durability).
- [`docs/settings.md`](docs/settings.md): every setting and its default.
- [`docs/targets.md`](docs/targets.md): every machine Neno builds for, how each program file is made, and what is planned.
- [`docs/faq.md`](docs/faq.md): why a model and not a normal compiler, and other questions.
- [`docs/compatibility.md`](docs/compatibility.md): the two version tracks (0.1.x and 0.2), what is pinned, and how to move between them.
- [`llms.txt`](llms.txt) and [`AGENTS.md`](AGENTS.md): short notes for coding agents that meet a `.neno` file.
- [`SECURITY.md`](SECURITY.md), [`CONTRIBUTING.md`](CONTRIBUTING.md), [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md).

## Licence

Code and model weights: Apache-2.0. The C runtime of the 0.1.x track (no longer in this repository): MIT-0. Programs you build with Neno are yours. See `LICENSE` and [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).
