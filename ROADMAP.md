# Roadmap

Neno is a language for backend servers that reads like English, and its compiler is a small model. The goal:
you write what the server should do, and the model writes the whole program.

How it moves:
- The language is **extended rather than changed**. That is a design goal: a program that builds today should build on
  later versions. 0.2.2 refuses some malformed text and some old flags that earlier versions accepted ([CHANGELOG.md](CHANGELOG.md)).
- The model stays **small** (about half a million parameters). A new version is the same size, trained on more.
- Every new model passes a **gate** before release: freshly generated held-out programs compiled and compared byte
  for byte with the reference, and the numbers are published. Every release also builds and checks the shipped examples.
- The model chooses the code of every line. The shell reads, names, checks, places and links, and writes the program file.

![Neno roadmap: since 0.2.1 the model writes all the code; 0.2.2 (current) toolchain fixes, same model; 0.2.3 the model update and native Windows, 0.2.4 the first GUI on Linux and an iOS server app, 0.2.5 database plugins, then 0.3](docs/img/roadmap.svg)

This page is the one public plan. Other pages link here instead of repeating version plans.
Words used here: **Windows** is the Microsoft operating system. **GUI** is a graphical app: a screen you can
see and click, as opposed to a server or a terminal program.

## By version

| Area | 0.2.1 | 0.2.2 (current) | 0.2.3 | 0.2.4 and 0.2.5 | 0.3 |
|---|---|---|---|---|---|
| **Who writes the program** | the model writes the whole program: your lines and the routines under them. No C runtime, no C compiler | the same model | a new model, one training round | | the model also reads the text of a small program |
| **Language** | `for each`, `repeat while`, variables, `define` for your own phrases, exact decimals, background tasks. Turing complete | | longer lists written in the source, timers, `when` events for signals, database sentences, system calls by name | | |
| **Storage** | Neno's own store, a default plugin written in Neno | | | MySQL and MongoDB plugins, over TLS | |
| **Plugins** | `use the NAME plugin`, every plugin locked by its sha256 | | | | plugins that call system functions |
| **Machines** | a Mac with Apple silicon, Linux arm64 and Linux x86-64 (the arm64 file also runs on Android). Windows through WSL (Ubuntu) | | a native program for Windows. WebAssembly | the first GUI, on Linux. An iOS app that runs a Neno server | GUI apps of every kind on every platform |
| **Tools** | `neno build`, `run`, `dev`, `test`, `lint`, `update`, `versions`. The `neno` tool itself is built by Neno from Neno source, with no Rust | build fixes, checked examples, clearer messages | `neno_build`, a tool coding agents call over MCP and HTTP. The rest of the tool in Neno | | a GGUF file that llama.cpp runs, and a thin layer written in Neno |
| **Serving** | event loop and keep-alive | | serving a folder of files from inside the program. A Docker image for linux/amd64 | | |

A blank cell means the level of the column before it carries on.

## 0.2.1

The model writes the whole program. The server, HTTP, JSON, storage, passwords and tokens are Neno programs
that the model wrote, built together with yours. The assembler for arm64 and x86-64, the linker, the program
file writers and the `neno` tool itself are written in Neno. Results are in [docs/safety.md](docs/safety.md) and
[docs/benchmarks.md](docs/benchmarks.md), the changes in [CHANGELOG.md](CHANGELOG.md), and how it relates to 0.1
in [docs/compatibility.md](docs/compatibility.md).

0.2.1 made the Mac a host again, and added `neno update`, versions side by side (`neno versions`, `use`,
`remove`), a project pin in the lock file, and the support policy in [docs/support.md](docs/support.md).

## 0.2.2 (current): toolchain fixes, same model

- Projects that have their own plugins folder build from inside it, and build messages are clearer.
- Every shipped example is built and checked before the release.
- The installation, language and toolchain documents match what ships. 0.2.2 uses the 0.2.1 model weights.

## 0.2.3: the model update

0.2.3 is the only full training round planned for 0.2.x. Before training, finish the grammar, reference compiler support and validated training and held-out data for every model-dependent feature planned before 0.3.0, even when the runtime feature ships later. Later 0.2.x releases may add targeted training only for specific gaps.

- **Language.** Longer lists written in the source, by lines such as `add these to the list`. Timers.
  `when` events for signals such as Ctrl-C. The database sentences the 0.2.5 plugins need. Asking the system
  for a call by its name, the way Windows and Apple systems are reached. Callbacks (`the address of "P"`), the
  iOS app needs. Sentences for outgoing HTTP requests, and the byte and packet sentences the TLS, MySQL and
  MongoDB plugins are written in. Event-loop sentences, finds with up to 20 conditions, and fixes for misread
  words.
- **Speed.** The expressions the fast engine needs. The fast engine ships only once it passes its build and
  output checks.
- **Windows.** A native Windows program: a Windows program file that calls the system libraries, with no C
  runtime. Windows through WSL stays available.
- **WebAssembly.** The same operations written as WebAssembly, for the browser, Node, Deno and Bun.
- **An agent tool.** `neno_build`: a tool that coding agents call over MCP and HTTP to build a Neno file.
- **Docker.** An image for linux/amd64 beside linux/arm64.
- **Serving.** The files of `serve the files in "folder"` inside the program.
- **The tool in Neno.** The load tool and the rest of the tool written in Neno, and the toolchain rebuilt byte
  for byte.
- **Design work for later targets.** A serverless request adapter and a WebAssembly (WASI) target.

## 0.2.4: the first GUI on Linux, and iOS

- A Neno program opens a GUI on a Linux desktop by speaking the X11 protocol itself, with no system library:
  it draws, reads keys and clicks, and redraws. It runs on X11, and on Wayland desktops through XWayland.
- Signals such as Ctrl-C and closing the GUI arrive as `when` events.
- **iOS.** An app that runs a Neno server, one screen with its address, tested on a phone.
- GUI apps on macOS, Windows, iOS and Android are 0.3.

## 0.2.5: database plugins

- MySQL and MongoDB plugins written in Neno, behind the same sentences as Neno's own store, chosen by a setting
  and never by changing the program. TLS written in Neno, on by default for a remote database.

## External communication

| Capability | Today (0.2.1, 0.2.2) | Planned |
|---|---|---|
| Serving REST APIs and receiving webhooks | Supported: routes, JSON, `take over the connection` | |
| Calling another API (HTTP) | No built-in sentence. A plugin can open a socket with system calls, or a program can run an installed CLI such as `curl` through the `proc` plugin (see [the language guide](docs/language-guide.md#connections-and-external-services)) | 0.2.3: the language and model data for outgoing requests. 0.2.5: the client, with HTTPS |
| HTTPS (TLS) | Not built in | 0.2.5: a TLS 1.3 client written in Neno |
| MySQL and MongoDB | Not yet; Neno's own store is the database | 0.2.5: plugins written in Neno, over TLS, chosen by a setting |
| Coding agents calling Neno | `neno build` on the command line | 0.2.3: `neno_build` over MCP and HTTP |

## Later, no version yet

- **x86-64.** Today an x86-64 program is converted: the model chooses the operations, and the linker, written
  in Neno, writes each one as its fixed x86-64 instruction group (see [docs/targets.md](docs/targets.md)). The
  converter stays as long as it is written in Neno and costs little. A model trained for x86-64 comes later; it
  replaces the converter only if it scores at least as well on the gate.
- **Wear OS.** Testing Linux arm64 programs on 64-bit Wear OS watches, once a watch is available for the test.
- **Apple Watch.** Apple Watch runs watchOS, not Wear OS, so it follows the iOS work.

## 0.3

The model does more of the work itself. The plan:

- **A model that reads the text.** Today the shell splits your source into lines and attaches the indented
  lines under each line. In 0.3 the model reads the text of a small program and attaches them, one output per
  program or block, for programs short enough for it to read at once.
- **A GGUF file.** The model as a `.gguf` file that llama.cpp runs, so `text in, program out` works with a
  standard engine.
- **A thin layer in Neno.** What stays outside the model is exact work: naming your texts, the checks, the
  linking and the plugin lock. It is written in Neno, so the whole path is the model, llama.cpp and one
  program built from Neno, with no Rust.
- **First proof.** A 5 to 10 line terminal program with no server, built from the GGUF and compared byte for
  byte with the build of the `neno` tool.
- **Interactive mode.** Type a sentence or a small program and get it built, and run in the sandbox if you
  ask, straight away: `neno repl` in a terminal, and tools to check, run and explain code for editors and
  coding agents over MCP. It can use the built-in engine or a local llama-server, and a session saves as a
  normal Neno file that builds to the same bytes.
- **GUI apps of every kind.** Plugins that call system functions, and sentences for a screen, text, a button,
  a list and a text field, one plugin per system. GUI apps with no server on Linux, iOS, Android, Mac and
  Windows from the same source.

Programs written for 0.2 build on every later version.

Every machine and how its program is made: [docs/targets.md](docs/targets.md). History is in [CHANGELOG.md](CHANGELOG.md).
