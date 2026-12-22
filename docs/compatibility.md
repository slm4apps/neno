# Compatibility and moving between versions

Neno has two tracks.

| Track | What it is | What changes in it |
|---|---|---|
| 0.1.x | The model writes the call pieces for every statement. A C runtime does the networking, JSON, storage (SQLite), passwords and settings, and building needs a C compiler. Builds on macOS with Apple silicon; programs for macOS arm64 and Android arm64. | Fixes only. |
| 0.2 | The model writes the whole program: your lines and the routines under them, as Neno plugins. Builds on a Mac with Apple silicon, Linux arm64 and Linux x86-64 (0.2.0 on Linux only); programs for all three (the Linux arm64 file also runs on Android). | The current line. |

`neno --version` prints six lines: the shell version, the edition, the language version, the ABI version, the newest model file marker the shell reads, and a compiler hash.

## What is pinned in 0.2

| Thing | Value in 0.2 | Rule inside 0.2.x |
|---|---|---|
| Language version | 3 | does not change |
| ABI version (how the model's units call the routines) | 2 | does not change |
| Model file format | `NENOW7` is the newest marker; this shell also reads `NENOW1` to `NENOW6` | a shell reads markers up to the one it was built for |
| Same source, lock file, model and shell | same code for each statement | holds for each statement |
| Data | one append-only file | stays readable by every 0.2.x build |

A fix in 0.2.x may change the shell or the model file. It never changes the language version or the ABI version. If a fix needs that, it is a new minor version.

## The lock file

What `FILE.neno.lock` holds, how to update it and how to turn it off is in `docs/reference.md`, "Lock files". For compatibility: a build never reuses an old program, it always builds again from your source. Accepted lines made with one model are ignored by another, so there is nothing to migrate; `neno build FILE.neno --repin` moves the pin and drops what went stale (never copy a lock file from 0.1 to 0.2).

## Moving from 0.1.x to 0.2

| Question | Answer |
|---|---|
| Does my source still build? | The language is extended, not changed, and the language version stays 3. Two things can differ. Words that 0.2 uses are reserved, so a name such as `part` or `kept` (for example `remember 0 as kept`) needs another name. And numbers are exact (see the next row). |
| Do I have to rebuild? | Yes. A program built by 0.1 never runs against 0.2 pieces and the reverse (the ABI version differs). |
| My data? | 0.1 keeps data in SQLite. 0.2 keeps rows in an append-only file of its own (`NENO_DB`, default `store.log`) and does not read a SQLite file. To move rows over, read them from the old program with a route that replies as JSON and add them to the new one with a route that takes a body. |
| Numbers with decimals? | 0.2 holds numbers as whole numbers of the smallest unit and is exact, with `divided by`, `remainder` and `round V to N decimals as NAME`. A calculation can differ from 0.1, which used floating point. |
| Which machines? | 0.2.2 builds and runs on a Mac with Apple silicon, Linux arm64 and Linux x86-64. 0.2.0 ran on Linux only. 0.1 builds on macOS with Apple silicon. |
| Settings? | The settings of a 0.2 program are listed in `docs/settings.md`. A setting that 0.1 had and is not there does nothing in 0.2. |
| Plugins? | Plugins are written in Neno and put in with `use the NAME plugin`. A program with no `use` line needs nothing new. |
| Can I run both? | Yes. They are separate installs with separate model files. Set `NENO_HOME` to keep them in separate folders, and pin the version you want (tags and installer pins are per version). |

## Support

0.1.x gets fixes while 0.2 is the current line, and stays supported for as long as the 0.2 notes say.
