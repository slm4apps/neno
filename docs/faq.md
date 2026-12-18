# Questions and answers

Short answers about Neno, what it does and how to use it.

## What is Neno?

A programming language for backend servers that reads like English, and a compiler for it that is a
small language model (about half a million parameters).

- You write sentences such as `when someone GETs /users/:id`.
- A small model reads each line and writes the short piece of machine code that calls Neno's runtime
  in the right order.
- The runtime (HTTP, JSON, database, passwords, settings) is C and is the same in every program. It is
  linked in with your C compiler, and SQLite holds the data.
- You get one native executable that serves HTTP.

Start with `docs/language-guide.md`.

<img src="img/how-it-works.svg" alt="Five steps from English to a program: (1) your English lines, (2) the shell splits the source and names your texts, (3) the model writes call chunks, (4) the shell checks, places and links them with the C runtime, (5) one native program." width="800">

This is **Neno 0.1.1, the model + runtime edition**. Edition 0.2 (model only) has the aim that the
model writes the whole program with no runtime (`docs/compatibility.md`).

## You have a reference compiler. Why a model?

Because the model is the idea.

- There is an ordinary compiler for the same sentences. It is a training tool: it makes the examples
  the model learns from, and it is the answer key the release gate marks the model against. It is not
  part of what you install.
- The project asks a different question: can a very small model be the compiler, reading your
  sentences and writing the machine code itself, with the shell around it checking every answer?
- A model can read a wording the grammar did not list, ask "did you mean" instead of failing with an
  error code, and grow by training data rather than by new parsing code.
- A learned compiler is checked: the shell checks everything the model writes, and we measure how
  often a line is wrong (`docs/safety.md`).

Where the work is done:

- The shell splits the source, names your texts, checks, places and links. For a long condition chain
  or a wide table it reads the line in pieces and puts the small joining chunks (push, and, or, then)
  between the model's pieces.
- Every other chunk, call and order for your statements comes from the model.
- The runtime those chunks call is C and is the same in every program. In 0.1 it is most of the file.
  Of the todo server (209,976 bytes) the model emitted 1,184 bytes (0.56 per cent), and of the hello
  program (109,640 bytes) 144 bytes (0.13 per cent), measured on 16 December 2026 on the release tree.

## Why not a normal compiler, or an agent that writes Rust?

A normal compiler would give you the same sentences with exact behaviour. We chose the model on
purpose, for the reason above.

An agent that writes Rust (or any general language) writes anything. Compare:

- **What gets reviewed.** An agent's output is source in a large language that pulls in a large
  dependency tree, and a person has to read it. A Neno program is a few dozen readable sentences,
  and the built file is the model's small call chunks in the order of your lines, plus the runtime of
  one C file and its includes.
- **Repeatability.** The same line gives the same code with the same model, on the same type of
  machine. An agent can write something different each time.
- **Size.** The todo example server with its web page inside is 209,976 bytes, and a plain hello
  program 109,640 bytes, on an Apple silicon Mac (the SQLite library of the system is not in those
  numbers; measured on 16 December 2026 on the release tree).
- **Reach.** An agent can write anything. Neno writes what its sentences say.

Neno also welcomes agents: a coding agent can write Neno as easily as English, and
`llms.txt` and `AGENTS.md` in the root of the repository tell it how.

## How do I check my program?

- A line the model is not sure about, or that fails a check, stops the build and says why.
- The measured gate numbers are published in `docs/safety.md`.
- Test the lines that guard data with real requests; `docs/safety.md` says how.
- Deploy the way `docs/production.md` describes.

## Can I write tools, not only servers?

Yes, since 0.1.1. A program with a `when the program starts` block runs once and exits, so it needs no
`serve on port`. It can keep values, calculate, loop with `for each`, hold bytes in a buffer, read and write files, take
command line arguments (`the argument 1`) and stop with an error code. You can also name your own phrases with `define` and
share them as plugins written in Neno. `examples/tools/sum-bytes.neno` is the shortest tool, and `docs/language-guide.md`
shows each sentence. There is no open-ended loop and no recursion yet.

## What platforms does it work on?

- **To build on:** macOS on Apple silicon, Linux (x86-64 or arm64) and Windows 11 (x86-64). `install.sh` (macOS, Linux)
  and `install.ps1` (Windows) install Neno in one command.
- **To run on:** macOS arm64 (the program you build is for the Mac you build on), Linux arm64 (`--target linux-arm64`,
  the default on Linux and Windows; `neno run` on Linux x86-64 starts it through the bundled `qemu-aarch64`), and Android arm64
  (`neno build --target android-arm64`, which needs the Android NDK and the SQLite amalgamation, runs in
  Termux or from `adb`). `docs/reference.md` has the build targets.

The one-line install downloads everything, the model file included (`https://huggingface.co/slm4apps/Neno`). Building from source needs Rust (`cargo`) and a C compiler.

## What does a built program do?

- **Requests.** Each request runs its lines once, from the top, and every request finishes.
- **Storage.** SQLite holds the data.
- **Tokens.** Signed with HS256, valid 30 days by default (`NENO_TOKEN_DAYS`).
- **Pages.** A page is a folder of files the program serves, and your JavaScript calls the API.
- **TLS and keep-alive.** Put a reverse proxy in front (`docs/production.md`).
- **Tests.** A test is a request you send.
- **The `id` column.** Every table gets an `id` column that the runtime makes (1, 2, 3, never reused).
- **Reply headers.** Every reply has `Content-Length` and `Connection: close`, and a `Content-Type`
  except on 204 and 304. A served file also has `X-Content-Type-Options: nosniff` and a `Cache-Control`
  header (`no-cache` unless `NENO_STATIC_MAX_AGE` is set).
- **Building.** The runtime is C, and the shell links it with your C compiler.
- **Messages.** Plain text, listed in `docs/errors.md`.

## How does it compare in speed?

A program Neno builds, measured on a phone (Galaxy A54, load tool on the same phone, 15 December 2026), answers about
1,750 read requests a second from 4 to 64 connections, with a median delay of 1.5 ms at 4 connections. A write that
is committed to SQLite waits for the disk sync and runs at about 23 to 86 a second on the default settings.
These are the numbers for Neno alone.

For a comparison we ran one small link shortener built five ways on the same phone: Neno, Express (Node), Flask
(Python), Rust (axum) and Go, all on SQLite defaults, with every connection closed after its reply (which is what a
Neno server always does). Reads: Neno was in the same band as Rust and Go (about 1,400 to 2,000 a second), about three
times Express and about eight times Flask. Writes on defaults were level with the others, 30 to 190 a second, because
they all wait for the disk. One phone, one small app, one run per row; differences under about 10 percent are noise.
The full tables are in
`docs/benchmarks.md`.

## Do I need a GPU or the internet to build?

No. The model runs on the CPU, inside the `neno` tool, in plain Rust with no dependencies. The model
file is about 2 MB. New lines take tens of milliseconds each on an Apple silicon Mac, and a line
the model has read before comes from a cache. Building does not use the network.

## Why does the build ask me about a line that looks right?

Because the model was not sure, and a model that is unsure and quiet is how silent errors happen.
`neno build FILE --show` shows what it chose, and `--yes` accepts it. See `docs/errors.md`.

## Can an AI assistant write Neno for me?

Yes. Tell it to read `llms.txt` (or put `AGENTS.md` in your project). It writes the file, runs
`neno build`, reads the answer, and corrects the line. You still test what it wrote.

## What is the licence?

The code is under Apache-2.0 and the runtime (`runtime/`) under MIT-0, so the programs you build carry no notice duty from it. The model file is under Apache-2.0. See `LICENSE` and `THIRD_PARTY_NOTICES.md`.

## Where do I report a problem?

A bug in the tool: an issue, with the information listed in `docs/errors.md`. A security problem,
including a line that builds and gives the wrong behaviour without any message: follow `SECURITY.md`.
