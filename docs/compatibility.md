# Compatibility and moving between versions

Neno has two tracks.

| Track | Edition | What it is | What changes in it |
|---|---|---|---|
| 0.1.x | model + runtime | The model writes the call chunks for every statement. A C runtime does the networking, JSON, storage (SQLite), passwords and settings. Building needs a C compiler. | 0.1.1 added sentences (variables, loops, bytes and files, programs that run once, your own phrases, plugins in Neno). After it, fixes. |
| 0.2 | model only | The aim is that the model emits the whole binary and there is no runtime. | New line (see "Moving from 0.1.x to 0.2"). |

`neno --version` prints six lines: the shell version, the edition (`model + runtime` for 0.1), the language version, the ABI version, the newest model file marker the shell reads, and a compiler hash (the sha256 of the runtime source built into the shell).

## What is pinned in 0.1.x

| Thing | Value in 0.1 | Rule inside 0.1.x |
|---|---|---|
| Language version | 3 | does not change. Sentences are added; none changes meaning. See the note on reserved words below. |
| ABI version (how the model's units call the runtime) | 1 | does not change |
| Model file format | `NENOW7` is the newest marker; this shell also reads `NENOW1` to `NENOW6` | a shell reads markers up to the one it was built for |
| Same source, lock file, model and shell | same code for each statement on the same type of machine | holds for each statement; the finished file also depends on your C compiler, the system SQLite and the output name |
| Data | one SQLite file | stays readable by every 0.1.x build |

A fix in 0.1.x may change the shell, the runtime or the model file. It never changes the language version or the ABI version. If a fix needs that, it is a new minor version.

## The lock file

`FILE.lock` (for example `app.neno.lock`) records the lines you accepted with `--yes`, each keyed by the model file and the line, and one `plugin NAME SHA256` line for each plugin the program uses (see below). A different model file, or an edited line, asks again. The lock file does not record the compiler hash, and a build never reuses an old binary: it always builds again from your source. A lock file made with one model is simply ignored by another, so there is nothing to migrate; delete it if you want a clean start (never copy one from 0.1 to 0.2).

## Plugins in 0.1.1

`use the NAME plugin` puts the blocks of a plain Neno file in place of the line. The shell looks for `plugins/NAME.neno` next to the program, then in `~/.neno/plugins/`. The first build writes `plugin NAME SHA256` into the lock file. When the plugin file changes, the build stops until you accept the change. A plugin holds `define` and `when the program starts` blocks only, and plugins do not use other plugins.

## Reserved words in 0.1.1

The language version stays 3, and every sentence a 0.1.0 program uses reads as before. One thing can still stop a 0.1.0 program: 0.1.1 reserves ten new words, `length`, `bits`, `byte`, `bytes`, `buffer`, `argument`, `first`, `file`, `program` and `current`. A program that uses one of them as the name of a table, a field or a held value no longer builds. Rename that name and build again. None of the examples that came with 0.1.0 uses one.

## Moving from 0.1.x to 0.2

The plan for moving. Each line becomes a checked statement before 0.2 ships.

| Question | Plan |
|---|---|
| Does my source still build? | The language version stays 3 unless the 0.2 notes say otherwise. A program that builds on 0.1 and uses only whole numbers is expected to build on 0.2. This is checked by building every example on both tracks. |
| Do I have to rebuild? | Yes. A binary built by 0.1 never runs against 0.2 pieces and the reverse (the ABI version differs). |
| My data? | 0.1 keeps data in SQLite. The 0.2 plan stores rows in a file of its own, so existing data needs a one-time import. |
| Numbers with decimals? | The 0.2 plan starts with whole numbers. A program that uses decimal numbers can stay on 0.1.x. |
| Which machines? | 0.1: build on macOS (Apple silicon), Linux (x86-64, arm64) or Windows 11 (x86-64); programs for macOS arm64, Linux arm64 and Android arm64. 0.2 is planned to start on Android and Linux arm64; macOS follows. |
| Plugins? | Plugins written in Neno come in 0.1.1; 0.2 adds more of them. A program with no `use` line for a plugin needs nothing new. |
| Can I run both? | Yes. They are separate installs with separate model files. Pin the version you want (tags and installer pins are per version). |

## Support

0.1.x gets fixes while 0.2 is being built, and stays supported for as long as the 0.2 notes say.
