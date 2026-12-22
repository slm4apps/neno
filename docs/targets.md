# Targets: where a Neno program runs, and how its file is made

This page is the one list of machines and systems. For each one it says how the program file is made, which
parts are written in Neno, how to build for it, and its status. Version plans are in [ROADMAP.md](../ROADMAP.md).

## Two ways to reach a machine

1. **The model writes it directly.** The model chooses the operations of each of your lines, and each operation
   is a fixed group of machine instructions for that chip. This is how arm64 programs are made today.
2. **A converter.** The model's operations stay exactly the same; only the instruction group written for each
   operation changes to the other chip's group. The converter makes no choice of its own: one operation, one
   fixed group. An operation with no group for the target is refused with a message that names it.

The model's output does not depend on the target, so the same line cache serves every target and the same
source gives the same operations on every machine.

## The list

| Target | `--target` | How the file is made | Status |
|---|---|---|---|
| Linux on arm64 (servers, Raspberry Pi 3/4/5 with a 64-bit system, cloud ARM) | `linux-arm64` | the model directly | supported |
| Android on arm64 (Termux or `adb`) | `android-arm64` (the same file as `linux-arm64`) | the model directly | supported |
| macOS on Apple silicon | `macos-arm64` | the model directly, plus the Mac runtime layer | supported |
| Linux on x86-64 | `linux-x86_64` | converter | supported |
| Windows | none yet | | through WSL (Ubuntu) today; a native Windows program is planned |
| WebAssembly (browser, Node, Deno, Bun, WASI) | none yet | | planned, not built |
| iOS (iPhone, iPad) | none yet | | planned: an app that runs a Neno server |
| Wear OS watches (64-bit) | the `linux-arm64` file | the model directly | not tested yet |
| Apple Watch | none yet | | later, after iOS (Apple Watch runs watchOS, not Wear OS) |

`--target native` (the default) builds for the machine you are on.

## What is written in Neno

Everything in the build path after the model is a Neno program, built by Neno:

- `neno build` itself, the reader, the checks and the linker (`plugins/linker.neno`). The linker lays the
  instruction group of each operation and fills in its fields (frame places, text and jump distances).
- The assemblers that turn the instruction groups into bytes: `plugins/assembler.neno` for arm64 and
  `plugins/assembler_intel.neno` for x86-64.
- The instruction groups are plain assembly text, one file per operation, in `tools/native/groups/linux-arm64/`,
  `tools/native/groups/macos-arm64/` and `tools/native/groups/linux-x86/`. The Neno program
  `tools/native/write_groups.neno` assembles them into the group table in `assets/native.txt`, which ships with
  `neno`.
- The program file writer (ELF for Linux, Mach-O for macOS).

No C compiler, assembler or linker from outside is used, on any target.

## How to use it

```sh
neno build app.neno                          # for this machine
neno build app.neno --target linux-x86_64 -o app-x86
neno build app.neno --target linux-arm64 -o app-arm   # also runs on Android
neno build app.neno --target macos-arm64 -o app-mac
```

Build the Linux targets from any supported host; build signed macOS output on a Mac (it uses the Mac's `codesign`).
Copy the file to the machine and run it. Docker images: [docs/docker.md](docker.md).

## The x86-64 converter

- What it does: the model writes the operations, and for `linux-x86_64` the linker writes each one with its
  x86-64 group instead of its arm64 group. Names, roles and the order of your texts are the same, so nothing
  is guessed.
- Cost, measured with a Neno 0.2.2 release candidate on a Mac with Apple silicon, one build of `examples/crud.neno`
  for each target: both took about the same time (about 3.6 s with the line cache filled, about 8.5 s without it;
  the x86-64 build was under 0.1 s slower). The x86-64 file is about 30 % larger (1.28 MB against 0.98 MB).
- Later: a model trained for x86-64. It replaces the converter only if it scores at least as well on the
  release gate. Until then the converter stays.

## Runs in the browser today

The site demos run real Neno server programs compiled for Linux arm64. The browser loads the static ELF into a small JavaScript AArch64 interpreter (`site/public/run/neno-run.js`). The interpreter implements the instructions the demos use and simulates the Linux system calls they need. It hands each request to the server as a simulated connection and reads back the HTTP reply. The program does not open a real socket or access the host filesystem.

This is a browser runner for the existing native target, not a WebAssembly target. It needs no separate model training.

## WebAssembly today

There is no WebAssembly target and no converter to WebAssembly yet: no `.wasm` writer and no WebAssembly
instruction groups exist. The plan is the converter route above: the same operations, each written as a fixed
WebAssembly group. Its version is in [ROADMAP.md](../ROADMAP.md).
