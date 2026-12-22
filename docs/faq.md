# Questions and answers

Short answers about Neno, what it does and how to use it.

## What is Neno?

A programming language for backend servers that reads like English, and a compiler for it that is a
small language model (about half a million parameters).

- You write sentences such as `when someone GETs /users/:id`.
- A small model reads each line and writes the machine code for it. It also wrote the routines
  underneath: the server, HTTP, JSON, storage, login. They are Neno programs.
- The shell splits your source, names your texts,
  checks every answer, places the pieces and links them.
- You get one native executable that serves HTTP.
- The language is Turing complete: `for each`, `repeat while`, variables and your own phrases with `define`.

Start with `docs/language-guide.md`.

<img src="img/how-it-works.svg" alt="Five steps from English to a program: your English lines, the shell splits the source and names your texts, the model writes the machine code, the shell checks, places and links it, one native program." width="800">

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

- The shell splits the source, names your texts, checks, places and links. It never chooses what the
  program does.
- The model chooses the operations for every statement of your source, in the order of your lines, and
  wrote the routines those statements call. For an x86-64 program the shell writes each operation the model
  chose in the x86-64 instructions for it.
- Because the routines are Neno too, a plugin you write in Neno goes through the same path.

## Why not a normal compiler, or an agent that writes Rust?

A normal compiler would give you the same sentences with exact behaviour. We chose the model on
purpose, for the reason above.

An agent that writes Rust (or any general language) writes anything. Compare:

- **What gets reviewed.** An agent's output is source in a large language that pulls in a large
  dependency tree, and a person has to read it. A Neno program is a few dozen readable sentences.
- **Repeatability.** The same line gives the same code with the same model. An agent can write something
  different each time.
- **Reach.** An agent can write anything. Neno writes what its sentences say.

Neno also welcomes agents: a coding agent can write Neno as easily as English, and
`llms.txt` and `AGENTS.md` in the root of the repository tell it how.

## How do I check my program?

- A line the model is not sure about, or that fails a check, stops the build and says why.
- The measured gate numbers are published in `docs/safety.md`.
- Test the lines that guard data with real requests; `docs/safety.md` says how.
- Deploy the way `docs/production.md` describes.

## What platforms does it work on?

- **To build and run on:** a Mac with Apple silicon, Linux on arm64 and Linux on x86-64. On Windows, use WSL (Ubuntu).
- **Programs:** `neno build` writes a program for the machine you are on. `--target linux-arm64`,
  `--target linux-x86_64` or `--target macos-arm64` writes another one. The arm64 file also runs on an Android phone, in Termux or from `adb`.
- **To install:** `curl` (or `wget`) and `tar`. No C compiler and no Rust. The model file is
  `https://huggingface.co/slm4apps/Neno`.

`docs/reference.md` has the details. `ROADMAP.md` says what comes next.

## What does a built program do?

- **Requests.** Each request runs its lines once, from the top, and every request finishes. An HTTP/1.1
  connection stays open for the next request unless the client sends `Connection: close`.
- **Storage.** The tables live in an append-only file (`NENO_DB`, default `store.log`). The storage is a plugin
  written in Neno, and it is the default.
- **Tokens.** Signed with HS256, valid 30 days by default (`NENO_TOKEN_DAYS`).
- **Pages.** A page is a folder of files the program serves, and your JavaScript calls the API.
- **TLS.** Put a reverse proxy in front (`docs/production.md`).
- **Tests.** `neno test` runs your `*.test.neno` files (`docs/testing.md`).
- **The `id` column.** Every table gets an `id` column that the program makes (1, 2, 3, never reused).
- **Reply headers.** Every reply has `Content-Length`, and a `Content-Type` except on 204 and 304. A served file
  also has `X-Content-Type-Options: nosniff` and `Cache-Control: no-cache`.
- **Messages.** Plain text, listed in `docs/errors.md`.

## How does it compare in speed?

A built program serves about 1,750 read requests a second from 4 to 64 connections, with a median delay of
1.5 ms at 4 connections, idles at about 0.7 MB and answers 51 to 101 ms after it starts, measured on a phone
with the load tool on the same phone.

For a comparison we ran one small link shortener built five ways on the same phone: Neno, Express (Node), Flask
(Python), Rust (axum) and Go. Reads: Neno was in the same band as Rust and Go (about 1,400 to 2,000 a second),
about three times Express and about eight times Flask. One phone, one small app, one run per row; differences
under about 10 percent are noise. The full tables are in `docs/benchmarks.md`.

## Do I need a GPU or the internet to build?

No. The model runs on the CPU, inside the `neno` tool, in an engine written in Neno with no dependencies. The model
file is about 2 MB. New lines take tens of milliseconds each, and a line
the model has read before comes from a cache. Building does not use the network.

## Why does the build ask me about a line that looks right?

Because the model was not sure, and a model that is unsure and quiet is how silent errors happen.
`neno build FILE --show` shows what it chose, and `--yes` accepts it. See `docs/errors.md`.

## What is the `.lock` file, and how do I update it?

`FILE.neno.lock` pins the Neno version, the model, the lines you accepted with `--yes` and the plugins
you use, so the same source builds the same program everywhere. Commit it. After an update, or when you
change a plugin on purpose, run `neno build FILE.neno --repin`: it updates every part and prints each
change. `--forget-yes` clears the accepted lines. `--no-lock` (one command) or `NENO_LOCK=off` (every
command) turns the lock file off. Every lock message names the command that fixes it.
See `docs/reference.md`, "Lock files".

## Can an AI assistant write Neno for me?

Yes. Tell it to read `llms.txt` (or put `AGENTS.md` in your project). It writes the file, runs
`neno build`, reads the answer, and corrects the line. You still test what it wrote.

## What is the licence?

The code and the model file are under Apache-2.0. The C runtime of the 0.1.x track (no longer in this repository) was under MIT-0. Programs you build with Neno are yours. See `LICENSE` and `THIRD_PARTY_NOTICES.md`.

## Does a model have a face?

Every model has a face.

## How much memory does a built program use?

As much as it needs, and it has no limit of its own. It takes memory a megabyte at a time, clears what a phrase made when the phrase
ends, and keeps its tables in an area of 8 MiB. It does not hand memory back to the system, so its resident size shows the most it has
needed. Set a cap with the service (`MemoryMax` in systemd, `--memory` in Docker). See "Memory" in `docs/language-guide.md` and
`docs/production.md`.

## Where do I report a problem?

A bug in the tool: an issue, with the information listed in `docs/errors.md`. A security problem,
including a line that builds and gives the wrong behaviour without any message: follow `SECURITY.md`.
