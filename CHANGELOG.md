# Changelog

## 0.2.0, the model writes the whole program

Release notes for 0.2.0 are in [`docs/release-0.2.0.md`](docs/release-0.2.0.md).

The model writes the code of every line of your source and the routines under it. There is no C runtime and no C compiler in the build: the server, JSON, storage, passwords, text and bytes helpers, the assembler and the linker are written in Neno. The shell reads your source, names your strings, places them and links.

Language:

- `repeat while CONDITION` loops, and `for each X in the LIST` in the body of a handler or phrase. Neno is Turing complete.
- Values and your own phrases: `remember V as NAME`, tables `kept in memory`, `define "NAME" taking A and B`, `give back V`, `do "NAME" with A and B as R`.
- Exact decimals: numbers are held as whole numbers of the smallest unit, with `divided by`, `remainder` and `round V to N decimals as NAME`. A calculation can differ from 0.1, which used floating point.
- Comparisons in `find ... whose`: `is less than`, `is more than`, `contains`.
- Plugins written in Neno: `use the NAME plugin`. The default plugins (store, json, crypto, text, bytes, request, reply, rows, login, system) are Neno source built with your program.

Build and tools:

- Hosts and output: Linux on arm64 and on x86-64. Programs run on Linux. The x86-64 programs are made by writing each operation the model chose in the x86-64 instructions for it.
- Installer needs `curl` (or `wget`) and `tar`; no compiler, no Rust.
- Data lives in an append-only file per table; there is no SQLite.
- The assembler (arm64 and x86-64) and the linker are written in Neno.
- `neno test` runs `*.test.neno` files.
- Fixed sizes are build-time errors with a plain message.
- Model GGUF: `neno.gguf` for llama.cpp (llama architecture, 265-token byte vocabulary), token-equal to the built-in engine on 28 of 28 test lines.

Model: about 0.5 million parameters (504,704), 2,018,843 bytes, context 16,384 tokens. Gate: 1,800 of 1,800 blocks exact, 0 silent.

Changed from 0.1.1 (everything else works as before; full list in [`docs/settings.md`](docs/settings.md) and [`docs/reference.md`](docs/reference.md)):

- Hosts: Linux arm64 and x86-64. The macOS and Windows downloads come back in 0.2.1; on Windows use WSL.
- `--target android-arm64` builds the Linux arm64 program, which runs on an arm64 phone. `--cc` and `--sqlite-c` are accepted and do nothing.
- Settings: `NENO_BIND` is now `NENO_HOST` (with `NENO_PORT`). `NENO_DB` names the data file, not a SQLite file. `NENO_DB_BUSY_MS`, `NENO_DB_JOURNAL` and `NENO_DB_SYNC` are gone with SQLite. Body, header, URL and time limits are fixed values (listed in the settings page). `NENO_MAX_LOOP` is not read: a loop runs until its condition ends; stop a program that loops for ever with `--time` or a signal.
- Reserved words: `caller repeat while kept memory position part field address system background connection stack`. A 0.1.1 program that uses one as a name stops with a message.
- Numbers are exact decimals (see above), so a calculation can give a different last digit than 0.1.1.

## 0.1.0, first public release

Release notes for 0.1.0 are this entry.

The first public version of Neno, the model + runtime edition: an English-like language for backend servers and a
compiler shell that reads each statement with a small model, which writes the call chunks for it, and links them with a
C runtime into one native program. Every setting and its default is in `README.md` and `docs/settings.md`.

- `neno build`, `neno run`, `neno dev`, `neno info`, `neno help` and `neno --version`.
- Tables, routes, JSON replies, validation, sign up and login, and serving a folder of static files.
- Host: macOS on Apple silicon. Targets: macOS arm64 and Android arm64.
- Example apps in `examples/`.
