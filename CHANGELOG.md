# Changelog

## 0.2.2, fixes, same model

Release notes for 0.2.2 are in [`docs/release-0.2.2.md`](docs/release-0.2.2.md). 0.2.2 uses the 0.2.1 model weights (`neno.nmw`, sha256 `40cee7c4...`).

Changed from 0.2.1:

- Builds reuse cached lines, so a second build of the same source is faster, and the build log says "cached" for the lines that came from the cache.
- `neno build --boxy` and `neno test --boxy` open the game while the command runs; press q to leave.
- `neno build` on a file with only comments stops with exit 2 and `there is nothing to build`. `neno build SOURCE --model FILE`, where FILE is not a Neno model file, stops with exit 2 and `not a Neno model file`. These are the messages in [`errors.md`](docs/errors.md).
- A table-row field used directly as a call argument works.
- `for each X in V` runs zero passes when V is missing (a file that does not exist, a setting that is not set); any other value that is not a list or bytes stops with exit 73.
- Negated text tests the language does not have (`does not start with`, `doesn't contain`, `ends with` and similar) stop the build with a "did you mean".
- `wait N seconds` accepts 0 to 86400 seconds. A value outside that range fails with a message that names the range.
- A range bound held as whole-number text (for example a setting or a field) is used as its number.
- An app folder with its own `plugins/` folder holding only its plugin (as the chess, poll and split examples do) builds without `--plugins`: the core plugins come from the installed Neno. A `--plugins` folder that lacks one of the core plugins stops with exit 2 and names the missing file.
- The sandbox can be turned off in one plain way: `--direct` for one `neno run`, `neno dev` or `neno test`, or `NENO_SANDBOX=off` for every run. `neno` then prints one line saying the sandbox is off, how to turn it back on, and where a server listens (all interfaces unless `NENO_HOST` is set). `neno test --direct` is new.
- Sandbox errors say their cause and the fix ([`safety.md`](docs/safety.md), "Sandbox errors and how to fix them").
- Settings ([`settings.md`](docs/settings.md)): `NENO_MAX_MEMORY` is new and sets the most memory a program may use (for example `64M` or `2G`; not set means no limit of Neno's own). `NENO_UPDATE_CHECK=off` turns off the update line after a build. `NENO_CACHE=off` builds without the line cache. `NENO_TEMPLATES` names the folder of starter files that `neno new` copies. `NENO_ASSETS`, `NENO_BUILD_TOOL`, `NENO_ENGINE` and `NENO_RELEASE_BASE` are for people who work on Neno.
- Lock files: `--repin` also records changed plugin hashes and drops unused plugin pins, `--forget-yes` clears remembered `--yes` readings, and `--no-lock` or `NENO_LOCK=off` turns the lock file off.
- Remove `--lines`, `--cc` and `--sqlite-c` from scripts; no replacement flags are needed. `NENO_NO_UPDATE_CHECK`, `NENO_NO_CACHE` and `NENO_TARGET` are replaced by `NENO_UPDATE_CHECK=off`, `NENO_CACHE=off` and `--target`. Each old name stops with exit 2 and a message.
- `--target linux-x86_64` is the name of the x86-64 Linux target (the old `linux-x86` still works). `neno build` refuses the options of `neno run` (`--time`, `--forever`, `--watch`, `--direct`, `--log`) with a message naming the option; `neno test` refuses `--target`.
- `neno help` lists `update`, `versions`, `use`, `remove`, `version` and `-V`, `--repin` and `-j`, and puts `info` and `selftest` under "for model developers".
- 53 examples build and pass the check assigned to them.
- The SLM4Apps Discord is linked from the README and the contributing guide.

## 0.2.1, updates and pinned versions

Release notes for 0.2.1 are in [`docs/release-0.2.1.md`](docs/release-0.2.1.md). The model file is the same as in 0.2.0 (`neno.nmw`, sha256 `40cee7c4...`); 0.2.1 changes the program, the installer and the documents.

- The Mac is a host again: 0.2.1 builds and runs on a Mac with Apple silicon, on Linux on arm64 and on Linux on x86-64 (0.2.0 was Linux only). `neno build --target` takes `linux-arm64`, `linux-x86` and `macos-arm64`; `android-arm64` is accepted and means `linux-arm64`. On Windows, use WSL (Ubuntu).
- The programs `neno`, `neno-build` and `neno-engine` are built by Neno from Neno source. There is no Rust and no C compiler. The release build reproduces itself byte for byte on all three targets.
- Installing needs no settings: the installer and `neno` find their own plugins, assets and engine.
- Versions sit side by side in `~/.neno/versions/X.Y.Z/`; `~/.neno/bin/neno` links to the active one. `install.sh --version X.Y.Z` (or `NENO_VERSION`) installs a given release.
- New commands: `neno update [--to X.Y.Z]`, `neno versions`, `neno use X.Y.Z`, `neno remove X.Y.Z`. Downloads are checked against the release's `SHA256SUMS`.
- After a build, at most once a day, one line says when a newer release exists (`NENO_NO_UPDATE_CHECK=1` turns it off).
- A project is pinned: the first line of `FILE.neno.lock` is `neno X.Y.Z model SHA256`, written by the first successful build. A build with another active version uses the pinned one when installed; `neno build --repin` moves the pin.
- Support policy: [`docs/support.md`](docs/support.md).

Changed from 0.2.0 (everything else works as before):

- Fixed a silent wrong result: a name at the top level of your program (such as `total`, `out` or `shown`) shared one slot with a local of the same name inside a phrase of the built-in routines (for example the ones `round` links), so a program could print 17 where 5 was right, with no message. The names of your program and of the built-in routines are now kept apart.
- Updates and versions side by side, `neno update`, `neno versions`, `neno use`, `neno remove`, the project pin and `neno build --repin`, and the update notice (all described above) are new.
- A bare decimal (`2.5` with no quotes): `neno lint` now only asks "did you mean" and changes nothing; before, `--write` put it in quotes for you.
- The documents were checked against the release model: wrong notes, a negative-number example, error examples and the status table were corrected, and the decimals, pin and lock text was added.
- The folders and files of the project lost the `02` in their names (plugins, tests, examples, tools); the public files no longer point into private folders.
- The 0.1 C runtime and its linker are no longer shipped, and the shell no longer links the 0.1 models.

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
