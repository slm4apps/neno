# Roadmap

Neno is a language for backend servers that reads like English, and its compiler is a small model. The goal:
you write what the server should do, and the model writes the whole program.

How it moves:
- The language is **extended, never changed**: a program that builds today builds on every later version.
- The model stays **small** (about half a million parameters). A new version is the same size, trained on more.
- Every version passes the same **gate** before release: thousands of programs compiled and compared byte for
  byte with the reference, and the numbers are published.
- The model writes every byte of the program's code. The shell reads, names, checks, places and links.

![Neno roadmap: 0.2 is out, next, then 0.2.2, then 0.3](docs/img/roadmap.svg)

## By version

| Area | 0.2 (out) | next | 0.2.2 | 0.3 |
|---|---|---|---|---|
| **Who writes the program** | the model writes the whole program: your lines and the routines under them. No C runtime, no C compiler | | | the model also reads the text of a small program |
| **Language** | `for each`, `repeat while`, variables, `define` for your own phrases, exact decimals. Turing complete | longer lists written in the source, background tasks and timers | | |
| **Storage** | Neno's own store, a default plugin written in Neno | | | |
| **Plugins** | `use the NAME plugin`, every plugin locked by its sha256 | | | plugins that call system functions |
| **Machines** | Linux arm64 and Linux x86-64 (the arm64 file also runs on Android) | macOS: the arm64 model and a Mac runtime layer. A model trained for x86-64 | Windows | apps of every kind on every platform |
| **Tools** | `neno build`, `run`, `dev`, `test`, `lint`, one-line install that needs `curl` or `wget` and `tar` | `neno_build`, a tool coding agents call over MCP and HTTP. Parts of the `neno` tool written in Neno | the rest of the tool in Neno | a GGUF file that llama.cpp runs, and a thin layer written in Neno |
| **Serving** | event loop and keep-alive | serving a folder of files from inside the program | | |

A blank cell means the level of the column before it carries on.

## 0.2 (out)

The model writes the whole program. The server, HTTP, JSON, storage, passwords and tokens are Neno programs
that the model wrote, built together with yours. The assembler for arm64 and x86-64 and the linker are written
in Neno too. Results are in [docs/safety.md](docs/safety.md) and [docs/benchmarks.md](docs/benchmarks.md), the
changes in [CHANGELOG.md](CHANGELOG.md), and how it relates to 0.1 in [docs/compatibility.md](docs/compatibility.md).

0.2.1 adds `neno update`, versions side by side (`neno versions`, `use`, `remove`), a project pin in the lock file,
and the support policy in [docs/support.md](docs/support.md).

## Next

- **Mac.** A Mac runtime layer on top of the arm64 model, so a program built for macOS on Apple silicon serves
  requests.
- **x86-64.** A model trained for x86-64. Until then an x86-64 program is the arm64 model's operations written
  in x86-64 instructions, and the dedicated model replaces that when it scores at least as well on the gate.
- **An agent tool.** `neno_build`: a tool that coding agents call over MCP and HTTP to build a Neno file.
- **Docker.** An image for linux/amd64 beside linux/arm64.
- **Serving.** The files of `serve the files in "folder"` inside the program.
- **Language.** Longer lists written in the source, by lines such as `add these to the list`, and background
  tasks and timers.
- **Tools in Neno.** The linker, the program file writers, the line format, the validator, the linter and the
  sha256 code written in Neno, byte for byte the same as the ones they replace.
- **Design work for later targets.** System library calls from Neno (the way Windows and iOS programs reach the
  system), a serverless request adapter, and a WebAssembly (WASI) target.
- **Phones and watches.** Testing Linux arm64 programs on 64-bit Wear OS watches.

## 0.2.2

- **Windows.** A program file for Windows, with the system's own libraries called from Neno, and the x86-64 model.
- **iOS.** An app that runs a Neno server, one screen with its address, tested on a phone.
- **WebAssembly.** A release through the same operations: the browser, Node, Deno and Bun.
- **The tool in Neno.** The test runner, the load tool and then the `neno` command itself.

## 0.3

The model does more of the work itself. The plan:

- **A model that reads the text.** Today the shell splits your source into lines and attaches the indented
  lines under each line. In 0.3 the model reads the text of a small program and attaches them, one output per
  program or block, for programs that sit well inside its reading window.
- **A GGUF file.** The model as a `.gguf` file that llama.cpp runs, so `text in, program out` works with a
  standard engine.
- **A thin layer in Neno.** What stays outside the model is exact work: naming your texts, the checks, the
  linking and the plugin lock. It is written in Neno, so the whole path is the model, llama.cpp and one
  program built from Neno, with no Rust.
- **First proof.** A 5 to 10 line terminal program with no server, built from the GGUF and compared byte for
  byte with the build of the `neno` tool.
- **Apps of every kind.** Plugins that call system functions, and sentences for a screen, text, a button, a
  list and a text field, one plugin per system. Apps with no server on iOS, Android, Mac and Windows from
  the same source.

Programs written for 0.2 build on every later version.

History is in [CHANGELOG.md](CHANGELOG.md).
