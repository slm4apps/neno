# Reference

The tool, its options, exit codes, files and settings, as they are in this release. For the language
itself read `docs/language-guide.md`. For every setting and its default read `docs/settings.md`. For
what the three kinds of answer look like read `docs/errors.md`.

## The `neno` command

```
neno new   NAME
neno build FILE.neno [-o OUT] [--model W.nmw] [--show] [--explain] [--yes] [--jobs N]
                     [--target linux-arm64|linux-x86|macos-arm64|android-arm64] [--plugins FOLDER]
neno run   FILE.neno [--model W.nmw] [--log] [--time SECS|0] [--forever] [--watch] [--direct]
neno dev   FILE.neno
neno test  [FILE|FOLDER] [--model W.nmw] [--time SECS]
neno lint  FILE.neno [--write]
neno info  W.nmw
neno selftest W.nmw GOLDEN
neno help | --help | -h
neno --version
```

`neno help` prints the usage. A command followed by `--help` or `-h` prints it too. An unknown
command prints the usage on standard error and exits 2. There is only one source file per command.

### `neno new`

`neno new NAME` creates the folder `NAME` in the folder you are in, with `app.neno` (a greeting and a table of
notes with a list route and an add route), `public/index.html` (a page that uses them), `README.md` and
`.gitignore`. The name is letters, digits, `-` and `_`. If `NAME` already exists the command stops with one line
and changes nothing. It prints the next two commands: `cd NAME`, then `neno run app.neno`.

### `neno build`

Compiles a source file into one native program. There is no C compiler, linker or runtime library in
the build: the model writes the code, and the shell checks it, places it and writes the program file.

| Option | What it does |
|---|---|
| `-o OUT` | Name of the program. Default: the source file name without `.neno`, in the folder you are in. |
| `--model W.nmw` | Use this model file for this command. See "The model file" below. |
| `--show` | After each line, print what the model wrote for it: the code pieces in order, the strings, and any child units. |
| `--explain` | After the reading of each line, print how sure the model was (the lowest confidence, where, and how many output tokens were under 90 percent). It only displays. It never changes the output. |
| `--yes` | Accept readings the build would otherwise ask about. Accepted lines are remembered in the lock file. |
| `--repin` | Move the project's pin (see "The pin") to the active Neno version and model. |
| `--jobs N`, `-j N` | Cores the model may use to read lines. Default: half the cores of the machine (at least 1). `NENO_JOBS` sets the same. The flag wins. |
| `--target T` | The machine the program is for: `linux-arm64`, `linux-x86` or `macos-arm64`. Default: the machine you are on. The two Linux targets can be built from any host, and all three from a Mac. `android-arm64` is accepted and means `linux-arm64` (the same file runs on an arm64 Android phone). `--cc` and `--sqlite-c` are accepted and ignored: there is no C compiler or SQLite in a 0.2 build. |
| `--plugins FOLDER` | The folder searched first for `use the NAME plugin` (`NENO_PLUGINS` sets the same). |

The options `--log`, `--time`, `--forever`, `--watch` and `--direct` are also accepted by `build`
because the options are read in one place, but they only mean something to `neno run`.

What a build prints:

- `neno: N blocks, model PATH (P parameters)` first.
- `neno: reading N new distinct line(s) on J of C core(s); the rest are cached or repeats` when
  lines are new to the model.
- One line per source line: `line 9: ok (56 bytes of code, 12 ms)`, or `cached` when the line cache
  had the reading.
- `built OUT` at the end, or the lines that stopped the build (see `docs/errors.md`).

<img src="img/build.svg" alt="A real build of examples/hello.neno: three source lines on the left, each with the line the tool prints (ok, bytes of code, cached or milliseconds), and the hex bytes the model emitted on the right." width="800">

A build also warns, without stopping, when there is no `serve on port` sentence (`the program will
stop when it starts`) and when a route is defined twice (`the first one that replies wins`).

The same source, lock file, model and shell version give the same code for each line.

### `neno run`

Builds into a private folder (mode 0700, removed at the end) and runs the program.

| Option | What it does |
|---|---|
| `--time SECS` | Stop the program after this many seconds. Default 60. `--time 0` means until you press Ctrl-C. |
| `--forever` | Run until you press Ctrl-C. |
| `--direct` | Run without the sandbox. See below. |
| `--log` | Pass `--log` to the program. |
| `--watch`, `-w` | Rebuild when the source file is saved, and restart the program with the new build. If a rebuild fails the previous version keeps running. |

All the `build` options (for example `--model`, `--yes`) work with `run` too.

The sandbox is `tools/sandbox/neno-sandbox`, installed with `neno`:

- On Linux it makes the file system read-only except a scratch folder when `bwrap` (bubblewrap) is
  installed and allowed. Without it only the time limit and the scratch folder apply, and it says so
  when it starts.
- The network is not restricted on Linux.
- Reading is never restricted.

With `--direct` there is no sandbox and the program listens on every network interface unless you set
`NENO_HOST`. A program you built with `neno build` and deploy runs as a normal process.
`docs/safety.md` explains what the sandbox covers.

### `neno dev`

`neno dev FILE.neno` is `neno run FILE.neno --watch --forever`: it runs until Ctrl-C and rebuilds
whenever the file is saved. It takes the same options.

### `neno test`

`neno test` runs every `*.test.neno` file in the folder (or the file you name), each in the sandbox,
and counts the checks. It exits 0 only if all pass. `docs/testing.md` shows how to write a test.

### `neno lint`

`neno lint FILE.neno` shows the capitals and spaces it would correct and asks about words that look
misspelled and about bare decimals (`2.5`: did you mean `"2.5"`?; it never changes them). `--write` puts the corrected text in the file. The linter is a Neno program.

### `neno info` and `neno selftest`

`neno info W.nmw` prints the shape of a model file, in the form
`d=64 layers=10 heads=4 vocab=265 ctx=16384 params=504704`. `neno selftest W.nmw GOLDEN` runs recorded
cases through the engine and prints how many were identical to the training program. They are for
people who work on models.

### `neno update`, `neno versions`, `neno use`, `neno remove`

Neno versions sit side by side in `~/.neno/versions/X.Y.Z/` (each holds the program, the sandbox tools, the plugins, the
examples and the model of that release). `~/.neno/bin/neno` is a link to the active one. These commands only move files and
download; they never touch your projects.

| Command | What it does |
|---|---|
| `neno update` | Looks up the latest release, downloads its bundle and model, checks the sha256 of both against the `SHA256SUMS` of that release, installs it beside the others, makes it active and prints the "Changed from" part of its release notes. Says so and stops when you already have the latest. Never runs by itself. |
| `neno update --to X.Y.Z` | The same for that version (also to go back to an older one). |
| `neno versions` | The installed versions (the active one is marked) and the versions of the release list. Offline it lists what is installed and says the list could not be reached. |
| `neno use X.Y.Z` | Makes an installed version the active one. |
| `neno remove X.Y.Z` | Deletes an installed version. The active version is refused: switch first. |

A download that does not match its checksum installs nothing. `neno update` needs `curl` (or `wget`) and `tar`. An install from
before 0.2.1 (files straight in `~/.neno`) is moved into `versions/` by the first `neno update`, so it stays installed.

After a successful `neno build`, at most once a day, one line on standard error says when a newer release exists
(`neno: Neno 0.2.1 is available (this is 0.2.0): run neno update`). The check runs in the background after a build (at most once a day), so the line appears on a later build, never the one that started the check; it never delays or fails a build,
and says nothing offline. `NENO_NO_UPDATE_CHECK=1` turns it off. `NENO_RELEASE_BASE` (a folder with `neno-VERSION-HOST.tar.gz`,
`SHA256SUMS`, `releases.atom` and `changelog-VERSION.md`) points `update` and `versions` at another server, as for the installer; it is meant for tests.

### `neno --version`

Prints six lines: the version of the shell (`neno 0.2.0`), the edition, the language version, the ABI
version, the newest model file marker the shell reads, and a compiler hash. Also `-V` and `version`.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | `build`: built. `run`: the program ended and exited 0. `help`, `--version`, `info`: fine. |
| 1 | `build`, `run` or `dev`: the build stopped before writing a program, because a line needs your answer or a check caught a wrong reading. Nothing was built. |
| 2 | The command could not do its job: bad option, missing file, no model file, unreadable model file, link failure, source that cannot be split into lines (for example a wrong indent). The message is on standard error, starting `neno:`. |
| 124 | `run` stopped the program because the time given by `--time` ran out. |
| 72 | A built program ended because it needed more memory than it may use (`NENO_MAX_MEMORY`, `ulimit -v` or the machine). |
| 73 | A built program ended because it wrote past the end of a buffer or a list. |
| other | `run` returns the exit status of the program when it ends on its own. |

A built program ends at once, with one line on standard error, when it cannot go on. The line says what ran out: `neno: stopped: out of memory
(the limit is NENO_MAX_MEMORY, ulimit -v or the machine)` and exit 72 when it cannot open more memory, and `neno: stopped: a buffer, list or reply is full
(see docs/settings.md)` and exit 73 when it writes past the end of a buffer or a list. One that the system ends for lack of memory ends with the signal KILL (137). A program that gets
SIGTERM or Ctrl-C stops at once: it has no handler, and every change is already written to the data file before the reply
(`docs/language-guide.md`, "Memory"; `docs/production.md`).

A built program ends with exit 71 and a message on standard error when it cannot listen on its port (for example
the port is in use). With `--log` (`neno run --log`, or `./app --log`) it prints one line per request on standard
output: `METHOD TARGET -> STATUS  route PATTERN  N us`, where the route is the pattern that answered, `(file)` for
a served file or `(none)`.

The messages are plain text on standard output (build progress and questions) and standard error
(`neno:` errors).

## Sentences that end, fail, wait or reach the system

These sentences have an effect on the whole run, so they are listed here. `docs/language-guide.md` explains them with examples.

| Sentence | What it does | Fails the statement when |
|---|---|---|
| `stop with the error V` | In a start step: V on standard error, exit 1. In a request: V on standard error, and the reply goes out. | never |
| `stop with the error V and N` | The same, with exit status N (1 to 255, any other number gives 1). | never |
| `fail with the message V` | Fails the running statement like a failure of the core. Start step: V on standard error, exit 1. Request: no reply, the server goes on. Task or stack: the run ends, the program goes on. | never |
| `take over the connection as C` | The core sends no reply and keeps the connection open. C holds its number. | not in a request, or taken over twice |
| `wait N seconds` | This request or task steps aside for N seconds and the others run. | N is not a whole number from 0 to 86400 |
| `make a stack of N bytes as S` | Makes a place to save running code, held as S. | N is not a whole number |
| `make a stack of N bytes for "PHRASE" as S` | Makes a stack that runs the phrase when it is first switched to. | N is under 16384, or there is no such phrase |
| `switch from the stack in A to the stack in B` | Saves the running code in A and carries on in B. | B has ended, holds no stack, or is A |
| `ask the system for call N with A, B and C as R` | Makes system call N with up to six values and holds the answer. | N is not in the fixed list |

A taken over connection that sees no reading or writing for `NENO_IDLE_SECS` (300) seconds is shut down.

## The model file

`--model`, `NENO_MODEL` and the installed `default.nmw` pick the model, in this order:

1. `--model W.nmw`,
2. the `NENO_MODEL` environment variable,
3. `~/.neno/versions/X.Y.Z/models/default.nmw`, the model of the version that runs (`NENO_HOME` moves `~/.neno`).

If a file named by `--model` or `NENO_MODEL` does not exist, the command stops with exit 2 and
does not fall back to the next place. With no model at all it says where it looked and how to get
one. The model is published at `https://huggingface.co/slm4apps/Neno`.

A `.nmw` file is plain little endian binary, not a pickle or any format that can run code. It holds:

- a marker: `NENOW1` to `NENOW7`, then a newline;
- five 32 bit numbers: width, layers, heads, vocabulary size and context length;
- the weights as 32 bit floats in a fixed order.

The loader checks the marker, checks that the header describes exactly the number of bytes that
follow, and only then reads the weights. A damaged, cut short or foreign file gives a one line
message and exit 2, never a crash. The engine is written in Neno, with no dependencies. The model
reads your lines one at a time. A line that does not fit in the context length stored in the
model file gets the message "this line is too long for the model"; split the line.

## Plugins

`use the NAME plugin` puts the file `NAME.neno` in place of the line. The shell looks for it in this order:

1. the folder of `--plugins`, else `NENO_PLUGINS`,
2. `plugins/` beside your source file,
3. `~/.neno/plugins`.

The sha256 of each plugin is recorded in the lock file as a line `plugin NAME SHA256HEX`. A first use adds
the line, and a plugin whose file has changed is refused. The default plugins (store, json, crypto, text,
bytes, request, reply, rows, login, system) are built into the program without a `use` line.

## The pin

The first successful build of a project writes the Neno version and the model it used as the first line of the lock file:
`neno 0.2.0 model 40cee7c4...` (the full sha256 of the model file). From then on:

- A build with another active version runs the pinned version when it is installed (the same bytes as before), and says so. When it is
  not installed the build stops with exit 2: `this project is pinned to Neno 0.2.0: run neno update --to 0.2.0, or neno build --repin to move it to 0.2.1`.
- A build with the pinned version but another model file stops with exit 2 and says which model the pin names.
- `neno build FILE.neno --repin` builds with the active version and model and writes the new pin. Nothing else changes a pin.
- A project with no pin line (made before 0.2.1) is pinned by its next successful build.

`neno run` and `neno test` follow the pin the same way. Commit the lock file to keep the whole team on one version.

## Files a build uses

| File | What it is |
|---|---|
| `FILE.neno.lock` | Next to your source: the pin (first line), the lines you accepted with `--yes`, for this model, and the `plugin NAME SHA256HEX` lines. A different model, or an edited line, asks again. It is a plain text file you can commit. Delete it to be asked again. |
| `~/.neno/cache/lines-ID.bin` | The line cache of one model: what the model read for each distinct line. It speeds builds up and can never change what a build produces. |
| `~/.neno/versions/X.Y.Z/` | One installed release: `bin/neno`, `tools/` (the sandbox), `plugins/`, `examples/` and `models/default.nmw`. |
| `~/.neno/bin/neno` | A link to the active version. |
| `~/.neno/examples` | A link to the examples of the active version. |
| `~/.neno/plugins/` | Plugins you wrote yourself, found by every version. |

Set `NENO_NO_CACHE=1` to turn the cache off. A missing or damaged cache is never an error: the work is
done again.

## The build output

A build writes one native program: your lines, the server, JSON, storage, login and the other
routines, all written by the model. The program needs no library and no other file to run. If the
source has `serve the files in "folder"`, the files under that folder (not links, not names starting
with a dot) are written next to the program under the same folder name, and the build says where. Start
the program from the folder that holds them.

| Target | Runs on |
|---|---|
| `linux-arm64` (default on an arm64 Linux) | Linux on arm64, and the same file on an arm64 Android phone (Termux or `adb`) |
| `linux-x86` (default on an x86-64 Linux) | Linux on x86-64 |
| `macos-arm64` (default on a Mac with Apple silicon) | a Mac with Apple silicon |

The `linux-x86` program has the same operations as the arm64 one: each operation the model chose is
written in the x86-64 instructions for it.

## `install.sh`

```
./install.sh [--version X.Y.Z] [--model WEIGHTS.nmw] [--bin DIR] [--uninstall] [--help]
```

The one-line command downloads the program for your system and the model, and checks the sha256 of both.
Run from a clone, `./install.sh` installs a program that Neno built (`--shell-archive FILE.tar.gz`, or `NENO_RELEASE_DIR` with `TARGET/bin/neno` inside, the folder of `tools/release/build.neno`) instead. It copies the sandbox tools, installs the
model into `~/.neno/versions/X.Y.Z/`, makes it the active version and links `neno` into `~/.local/bin` (or `DIR`).
`--version X.Y.Z` (or `NENO_VERSION`) installs that release instead of the one the script was published with, checking the
bundle and the model against the `SHA256SUMS` of that release. `--uninstall` removes the link and every version in `NENO_HOME`.
Hosts: a Mac with Apple silicon, Linux on arm64 and Linux on x86-64.
