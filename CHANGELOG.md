# Changelog

## 0.1.1, tools and plugins in Neno

Release notes for 0.1.1 are this entry. 0.1.1 adds the sentences needed to write tools and plugins in Neno itself, and a new model file that reads them. Programs that run once, and servers, build the same way as before.

**One thing can stop a 0.1.0 program from building.** Ten words are now reserved and can no longer be the name of a table, a field, a held value or a parameter: `length`, `bits`, `byte`, `bytes`, `buffer`, `argument`, `first`, `file`, `program` and `current`. A 0.1.0 program that uses one of them as a name no longer builds. Rename the name (for example `file` to `upload`) and build again. None of the examples that came with 0.1.0 uses one. The language version stays 3 and the ABI version stays 1.

Language:

- Values: `remember V as NAME` and `calculate A plus B as NAME`, with `minus`, `times`, `divided by`, `remainder`, `and bits`, `or bits`, `xor bits`, `shifted left by` and `shifted right by`. Hex numbers such as `0xFF`.
- Loops: `for each X in the LIST` and `for each X from A to B` (both ends included; at most `NENO_MAX_LOOP` passes).
- Bytes: `make a buffer of N bytes as NAME`, `the byte at P of NAME`, `put the byte V at P of NAME` and `the length of V`.
- Files and the command line: `read the bytes of the file V as NAME`, `write V to the file P`, `write the first N bytes of V to the file P`, `the argument N` (the words after `--`) and `stop with the error V and N`. Paths are relative to `NENO_FILES`; a path with a leading `/` or a `..` part is refused.
- Programs that run once: `when the program starts`. A program with a start block needs no `serve on port`; it exits 0, or 1 when a step fails, or N after `stop with the error V and N`.
- Your own phrases: `define "NAME" taking A and B`, `give back V` and `do "NAME" with A and B as R`. A phrase cannot call itself, calls nest at most 64 deep, and names a phrase sets belong to that call unless they were made at program level.
- Plugins: `use the NAME plugin` reads `plugins/NAME.neno` next to the program, then `~/.neno/plugins/`. The lock file pins each plugin by sha256 (a `plugin NAME SHA256` line), and a changed plugin stops the build until you accept it. A plugin holds `define` and `when the program starts` blocks and does not use other plugins.
- `add a row to T with F as V and G as W` adds a row from held values.
- `remember` and `make a buffer` at program level (outside every block) are shared by every handler and phrase.
- The new sentences can be used after `if CONDITION,` and under `otherwise`.

Fixes:

- `set the header "X"` replaces an earlier header of the same name, and a set `Content-Type` replaces the default.
- `if there is none` is true after `find all` with an empty result.

Tool and runtime:

- `neno --version` prints `NENOW7` as the newest model marker; the shell reads `NENOW1` to `NENOW7`.
- A built program reads three more settings: `NENO_FILES` (default `.`), `NENO_MAX_BUFFER` (default 64 MiB) and `NENO_MAX_LOOP` (default 16,777,216).
- Exit code 72 now means neither a `serve on port` sentence nor a start block. After `--` a built program takes its own arguments.
- The installers (`install.sh`, `install.ps1`) install 0.1.1 and its model.

Model: a new model file, marker `NENOW7`, the same size as 0.1.0 (504,704 parameters). On eight held-out sets of lines it never saw in training (400 lines each), it wrote 3,187 of 3,200 (99.6%). Whole programs and the release gate: 17 of 17 built exactly as the reference does and printed their expected output, 0 caught, 0 silent; 5,600 of 5,600 blocks exact, 0 caught, 0 same, 0 silent.

Known limit: A `whose` filter that compares with `true`, `false` or a number (for example `whose done is false`) is refused by the checks: the build stops with a message and nothing wrong is built. Write the value as text or rephrase the line. A later version fixes this.

Examples: `examples/games/` (Game of Life, tic-tac-toe and hangman) and `examples/tools/` (`sum-bytes.neno`, and `translate-x86.neno`, an arm64 to x86-64 translator checked on two test units).

Docs: the language guide, reference, settings, errors, compatibility and FAQ describe the new sentences, settings and messages.

## 0.1.0, first public release

Release notes for 0.1.0 are this entry.

The first public version of Neno, the model + runtime edition: an English-like language for backend servers and a
compiler shell that reads each statement with a small model, which writes the call chunks for it, and links them with a
C runtime into one native program. Every setting and its default is in `README.md` and `docs/settings.md`.

- `neno build`, `neno run`, `neno dev`, `neno info`, `neno help` and `neno --version`.
- Tables, routes, JSON replies, validation, sign up and login, and serving a folder of static files.
- Host: macOS on Apple silicon, Linux (x86-64, arm64) and Windows 11 (x86-64). Targets: macOS arm64, Linux arm64 and Android arm64.
- Example apps in `examples/`.
