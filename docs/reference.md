# Reference

The tool, its options, exit codes, files and settings, as they are in this release. For the language
itself read `docs/language-guide.md`. For every setting and its default read `docs/settings.md`. For
what the three kinds of answer look like read `docs/errors.md`.

## The `neno` command

```
neno new   NAME
neno build FILE.neno [-o OUT] [--model W.nmw] [--show] [--explain] [--yes] [--jobs N | -j N]
                     [--repin] [--forget-yes] [--no-lock] [--boxy]
                     [--target native|macos-arm64|linux-arm64|linux-x86_64|android-arm64] [--plugins FOLDER]
neno run   FILE.neno [--model W.nmw] [--log] [--time SECS|0] [--watch | -w] [--direct]
                     [--repin] [--forget-yes] [--no-lock]
neno dev   FILE.neno [the options of neno run]
neno test  [FILE|FOLDER] [--model W.nmw] [--time SECS] [--direct] [--plugins FOLDER] [--jobs N | -j N]
                     [--repin] [--forget-yes] [--no-lock] [--boxy]
neno lint  FILE.neno [--write]
neno update [--to X.Y.Z]
neno versions
neno use    X.Y.Z
neno remove X.Y.Z
neno help | --help | -h
neno version | --version | -V

for model developers:
neno info  W.nmw
neno selftest W.nmw GOLDEN
neno link TARGET OUT UNITS.txt
```

The sandbox is on by default. `--direct` turns it off for one command; `NENO_SANDBOX=off` turns it off
for every command (`docs/safety.md`, "Turning the sandbox off"). The lock file is on by default too.
`--no-lock` turns it off for one command; `NENO_LOCK=off` turns it off for every command ("Lock files").

`neno help`, `neno --help` and `neno -h` print the general usage. `--help` or `-h` after `build`, `run`, `dev`,
`test`, `info`, `selftest` or `new` prints the same general usage; the other commands are described on this page. The
low-level commands below ("Low-level release and diagnostic commands") are not in the usage. An unknown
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
| `--boxy` | Play the small terminal game while the build runs. The last six non-blank lines of output (fewer in a short terminal) show under the game. See below. |
| `--show` | After each line, print what the model wrote for it: the code pieces in order, the strings, and any child units. |
| `--explain` | After the reading of each line, print how sure the model was (the lowest confidence, where, and how many output tokens were under 90 percent). It only displays. It never changes the output. |
| `--yes` | Accept readings the build would otherwise ask about. Accepted lines are remembered in the lock file. |
| `--repin` | Update the lock file: the pin, changed plugins, unused plugins (see "Lock files"). |
| `--forget-yes` | Clear the lines accepted with `--yes` from the lock file (see "Lock files"). |
| `--no-lock` | Do not read or write the lock file for this command; `NENO_LOCK=off` does it for every command (see "Lock files"). |
| `--jobs N`, `-j N` | Cores the model may use to read lines. Default: half the cores of the machine (at least 1). `NENO_JOBS` sets the same. The flag wins. |
| `--target T` | The machine the program is for: `macos-arm64`, `linux-arm64` or `linux-x86_64`, or `native` (the machine you are on, the default). `linux-x86` is accepted as an older name of `linux-x86_64` (the release scripts use it). The two Linux targets can be built from any host, and all three from a Mac. `android-arm64` is accepted and means `linux-arm64` (the same file runs on an arm64 Android phone). A 0.2 build uses neither a C compiler nor SQLite. |
| `--plugins FOLDER` | The folder searched first for `use the NAME plugin` (`NENO_PLUGINS` sets the same). |

The options of `neno run` (`--time`, `--forever`, `--watch`, `--direct`, `--log`) are refused by `neno build`
with a message that names the option (exit 2): `neno build` only builds.

What a build prints:

- `neno: N blocks, model PATH (P parameters)` first.
- `neno: reading N new distinct line(s) on J of C core(s); the rest are cached or repeats` when
  lines are new to the model.
- One line per source line: `line 9: ok (56 bytes of code, 12 ms)`, or `cached` when the line cache
  had the reading.
- `built OUT` at the end, or the lines that stopped the build (see `docs/errors.md`).

<img src="img/build.svg" alt="A real build of examples/hello.neno: three source lines on the left, each with the line the tool prints (ok and the bytes of code, or milliseconds), and the hex bytes the model emitted on the right." width="800">

A build also warns, without stopping, when there is no `serve on port` sentence (`the program will
stop when it starts`) and when a route is defined twice (`the first one that replies wins`).

The same source, lock file, model and shell version give the same code for each line.

### `neno run`

Builds into a private folder (mode 0700, removed at the end) and runs the program.

| Option | What it does |
|---|---|
| `--time SECS` | Stop the program after this many seconds. Default 60. `--time 0` means until you press Ctrl-C. |
| `--forever` | Another name for `--time 0`, kept for scripts. When both are given, the last one wins. |
| `--direct` | Run without the sandbox, for this run. See below. |
| `--log` | Pass `--log` to the program. |
| `--watch`, `-w` | Rebuild when the source file is saved, and restart the program with the new build. If a rebuild fails the previous version keeps running. |

All the `build` options (for example `--model`, `--yes`) work with `run` too.

The sandbox is `tools/sandbox/neno-sandbox`, installed with `neno`:

- On a Mac the program may write only to a scratch folder and connect only to this machine.
- On Linux it makes the file system read-only except a scratch folder when `bwrap` (bubblewrap) is
  installed and allowed. Without it only the time limit and the scratch folder apply, and it says why
  and how to fix it when it starts.
- The network is not restricted on Linux.
- Reading is never restricted.

For automation, the shipped sandbox launcher can probe the file guard without starting your program, or refuse to
start a program without a working guard (exit 125). These are options of the launcher, not of `neno run`; [safety.md](safety.md)
lists them.
The launcher stops a program after its time with `perl`, or else `timeout`; with neither it starts nothing and exits 1.

With `--direct`, or `NENO_SANDBOX=off` for every run, there is no sandbox: `neno` prints one line that
says so and how to turn it back on, and the program listens on every network interface unless you set
`NENO_HOST` (for example `NENO_HOST=127.0.0.1`). A program you built with `neno build` and deploy runs as
a normal process. `docs/safety.md` explains what the sandbox covers, and lists each sandbox error with its fix.

### `neno dev`

`neno dev FILE.neno` is `neno run FILE.neno --watch --time 0`: it runs until Ctrl-C and rebuilds
whenever the file is saved. `--repin` and `--forget-yes` act on the first build only, not on each rebuild. It takes the options of `neno run`, `--direct` included.

### `neno test`

`neno test` runs every `*.test.neno` file in the folder (or the file you name), each in the sandbox,
and counts the checks. It exits 0 only if all pass. `docs/testing.md` shows how to write a test.
A test file whose header comment has a line `# neno test: skip REASON` is not built or run when found by a folder run: `neno test` prints `skip FILE: REASON` and counts it as skipped, not as passed, and skips do not change the exit status. Naming the file (`neno test FILE`) runs it as normal.

| Option | What it does |
|---|---|
| `--time SECS` | Stop each test program after this many seconds. |
| `--direct` | Run the test programs without the sandbox (`NENO_SANDBOX=off` does the same for every run). Each still runs in its own scratch folder with the time limit. |
| `--plugins FOLDER` | The folder searched first for `use the NAME plugin`, as for `neno build`. |
| `--jobs N`, `-j N` | Cores the model may use to read lines, as for `neno build`. The test files are still built and run one after the other. |
| `--model W.nmw` | The model file, as for `neno build`. |

`--target` is refused: the tests run on this machine.

`neno test ... --boxy` also works. For builds and tests that take more than a moment, `--boxy` opens the game in the terminal.
Press **q** to leave the game and watch the rest of the command normally. When the command finishes, the game closes after three seconds
and the command output is shown. The command keeps its usual exit code. If standard input or output isn't a terminal,
the command runs normally and prints one note on standard error.

### `neno lint`

`neno lint FILE.neno` shows the capitals and spaces it would correct and asks about words that look
misspelled and about bare decimals (`2.5`: did you mean `"2.5"`?; it never changes them). `--write` puts the corrected text in the file. The linter is a Neno program.

### `neno info` and `neno selftest`

`neno info W.nmw` prints the shape of a model file, in the form
`d=64 layers=10 heads=4 vocab=265 ctx=16384 params=504704`. `neno selftest W.nmw GOLDEN` runs recorded
cases through the engine and prints how many were identical to the training program. They are for
people who work on models, so `neno help` lists them under "for model developers".

### `neno link`

`neno link TARGET OUT UNITS.txt` links a file of units that were already compiled into one program and
writes it to `OUT`. `TARGET` is `macos-arm64`, `linux-arm64` or `linux-x86` (the linker's name for
`linux-x86_64`). `UNITS.txt` is the units file a build writes, not a Neno source file. The parity tests use
it to compare linkers; to make a program from source, use `neno build`.

### Low-level release and diagnostic commands

These are used by installers, release tools and tests. They are not listed in the general help.

- `neno adopt-flat` is the installer's migration hook for layouts that predate `versions/`.
- `neno update-check` is the background worker that records the latest available version. Set
  `NENO_UPDATE_CHECK` to control the after-build notice; you do not need to run the worker yourself.
- `neno fingerprint [--model MODEL]` draws a picture of the model file in the terminal.
- `neno boxy` plays the small terminal game of `examples/games/boxy.neno` (`docs/terminal.md`).
- `neno runtime build --model W.nmw --loop FILE --plugins DIR --values FILE --bytes FILE --out FILE [--jobs N]`
  compiles the three runtime files of a release with the model, line by line, and writes them to the
  `--out` file as the sections `R loop`, `R values` and `R bytes`. The release tools use it to make the native assets.

The low-level `neno-build` tool (not `neno build`) also takes these options for bootstrapping and
checking a release:

| Option | Use |
|---|---|
| `--stage0 PATH` | Path to the bootstrap tool. |
| `--engine PATH` | Path to the native engine that reads lines not in the cache. |
| `--assets DIR` | Directory of native assets used by the linker. |
| `--section NAME` | Write the compiled units as a named section, without linking an executable. |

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
and says nothing offline. `NENO_UPDATE_CHECK=off` turns it off. `NENO_RELEASE_BASE` (a folder with `neno-VERSION-HOST.tar.gz`,
`SHA256SUMS`, `releases.atom` and `changelog-VERSION.md`) points `update` and `versions` at another server, as for the installer; it is meant for tests.

### `neno --version`

Prints six lines: the version of the shell (`neno 0.2.2`), the edition, the language version, the ABI
version, the newest model file marker the shell reads, and a compiler hash. `neno version` and `neno -V` do the same.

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
| `stop with the error V` | Writes V on standard error and ends the program. In a start step the exit status is 1. In a request it ends the server too, so that request gets no reply. | never |
| `stop with the error V and N` | The same, with exit status N (1 to 255, any other number gives 1). | never |
| `fail with the message V` | Writes V on standard error and ends the program, as `stop with the error V` does. In a start step the exit status is 1. | never |
| `take over the connection as C` | The core sends no reply and keeps the connection open. C holds its number. | not in a request, or taken over twice |
| `wait N seconds` | Pauses the program for N seconds. In a server, requests that arrive meanwhile are answered after the pause. | N is not a whole number from 0 to 86400 |
| `make a stack of N bytes as S` | Makes a place to save running code, held as S. | N is not a whole number |
| `make a stack of N bytes for "PHRASE" as S` | Makes a stack that runs the phrase when it is first switched to. | N is under 16384, or there is no such phrase |
| `switch from the stack in A to the stack in B` | Saves the running code in A and carries on in B. | B has ended, holds no stack, or is A |
| `ask the system for call N with A, B and C as R` | Makes system call N with up to six values and holds the answer. | N is not in the fixed list |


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

## Reserved words

The words that cannot be the name of a table, a field or a held value ([why, and what to use instead](reserved-words.md)).

<!-- reserved-words:begin -->
<!-- generated from the `reserved` line of lang/grammar by tools/docs/reserved_words.neno; do not edit by hand -->
78 reserved words. None of them can be the name of a table, a field or a held value; inside a quoted string, or as a key of the JSON a program reads or writes, they are ordinary text.

- `a`, `address`, `all`, `among`, `an`, `and`, `argument`, `as`, `at`
- `background`, `bearer`, `bits`, `body`, `buffer`, `byte`, `bytes`
- `caller`, `connection`, `contains`, `current`
- `defaulting`, `descending`
- `each`, `empty`, `error`, `everything`
- `false`, `field`, `file`, `files`, `first`, `followed`, `for`, `from`
- `have`, `header`
- `if`, `in`, `is`, `it`
- `kept`
- `least`, `length`, `less`
- `matches`, `memory`, `missing`, `more`, `most`, `must`
- `new`, `none`, `not`, `number`
- `of`, `or`, `otherwise`
- `part`, `path`, `position`, `program`
- `query`
- `repeat`
- `setting`, `stack`, `starts`, `system`
- `than`, `the`, `there`, `time`, `to`, `token`, `true`
- `unique`
- `while`, `whose`, `with`
<!-- reserved-words:end -->

## Plugins

`use the NAME plugin` puts the file `NAME.neno` in place of the line. The shell looks for it in this order:

1. the folder of `--plugins`, else `NENO_PLUGINS`,
2. `plugins/` beside your source file,
3. `~/.neno/plugins`.

The sha256 of each plugin is recorded in the lock file ("Lock files" below: `--repin` accepts a changed
plugin). The default plugins (store, json, crypto, text,
bytes, request, reply, rows, login, system) are built into the program without a `use` line.

<a id="the-pin"></a>
## Lock files

`FILE.neno.lock` sits next to your source. Neno writes it; you commit it. It is plain text. This is
the lock that `neno build shop.neno --repin` writes for `examples/shop`:

```
neno 0.2.2 model 40cee7c48a3a9791e91711c0619c61fb712cc3487be1c026251cdb0f6705e2d9
plugin pricing 5c0cf1c2b7aff2a657946360a5d393dd5db422e9147aa51fc450f0843f01efbd
plugin money 718c846833437741853d214deabb014ab24a61ae8a76b369938f4e9444e051aa
plugin checks 65456bba422ad12600c50508e839aaa377b96ae023b272e69d549aceea0e0bbb
```

- The first line is the pin: the Neno version and the sha256 of the model file.
- Each plugin line names a plugin you use and the sha256 of its file, one per plugin.
- A line you accepted with `--yes` adds one more line: the model id and the hash of that line.

Why: with the lock file, the same source gives the same program on every machine and on every day.
The pin keeps the version and model, the accepted lines keep your answers to "did you mean", and the
plugin lines make sure nobody changed a plugin under you.

What a build does with it:

- The first successful build writes the pin. A build with another active version runs the pinned
  version when it is installed, and says so.
- The first use of a plugin adds its line. A plugin whose file changed is refused.
- `--yes` adds the lines it accepted. A different model, or an edited line, asks again.
- `neno run`, `neno dev` and `neno test` use the lock file the same way as `neno build`.

**Update it** (one command, for every part):

| Command | What it changes |
|---|---|
| `neno build FILE.neno --repin` | Everything that went stale: the pin moves to the active version and model; each changed plugin gets its new sha256 (printed `old -> new`); plugins no longer used are dropped; accepted lines of another model are dropped. Lines you accepted for this model stay. |
| `neno build FILE.neno --forget-yes` | Clears every accepted line. The build asks again (add `--yes` to accept again). The pin and plugin lines stay. |

`--repin` and `--forget-yes` also work with `neno run`, `neno dev` and `neno test`. The lock file is
written only when the build succeeds (the cleared lines of `--forget-yes` are gone before the build).

**Turn it off**: `--no-lock` for one command (build, run, dev, test), or `NENO_LOCK=off` (also `0`,
`no`, `false`) for every command. Nothing is read or written, so the version, model and plugins are
not checked. `neno` says this in one line, with how to turn it on again. Unset `NENO_LOCK` (or set
`NENO_LOCK=on`) to use the lock file again. The default is on.

**Team use**: commit the lock file. Whoever updates Neno or a plugin runs `--repin`, checks that the
build and tests pass, and commits the new lock file. A project with no pin line (made before 0.2.1)
is pinned by its next successful build. To keep a team on one version without a pin, install it with
`install.sh --version X.Y.Z`.

**What each message means** (all exit 2, and the build changes nothing):

| Message | Fix |
|---|---|
| `this project is pinned to Neno 0.2.0: run neno update --to 0.2.0 to install it, or neno build FILE.neno --repin to move the pin to 0.2.2` | Install the pinned version, or move the pin. |
| `this project is pinned to model A but this build would use model B: use the pinned model (--model), or neno build FILE.neno --repin to move the pin to this model` | Use that model file, or move the pin. |
| `the NAME plugin changed: PATH has sha256 A but the lock file says B. If you changed it on purpose, run neno build FILE.neno --repin ...` | Your edit: `--repin`. Not yours: put the old file back. |
| `cannot repin with the lock off` (also `cannot clear readings with the lock off`) | Leave out `--no-lock`, or unset `NENO_LOCK`. |
| `cannot write FILE.neno.lock` | Make the folder writable, or build with `--no-lock`. |

Deleting the lock file also works: the next build writes a new one and asks about every unsure
line again. `--repin` is the way that keeps your answers.

## Files a build uses

| File | What it is |
|---|---|
| `FILE.neno.lock` | Next to your source: the pin, the lines you accepted with `--yes` and the plugin lines. See "Lock files". |
| `~/.neno/cache/lines-ID.bin` | The line cache of one model: what the model read for each distinct line. It speeds builds up and can never change what a build produces. |
| `~/.neno/versions/X.Y.Z/` | One installed release: `bin/neno`, `tools/` (the sandbox), `plugins/`, `examples/` and `models/default.nmw`. |
| `~/.neno/bin/neno` | A link to the active version. |
| `~/.neno/examples` | A link to the examples of the active version. |
| `~/.neno/plugins/` | Plugins you wrote yourself, found by every version. |

A missing or damaged cache is never an error: the work is done again. To clear the cache, delete the `cache` folder; `NENO_CACHE=off` builds without it (docs/settings.md).

## The build output

A build writes one native program: your lines, the server, JSON, storage, login and the other
routines, all written by the model. The program needs no library and no other file to run. If the
source has `serve the files in "folder"`, the files under that folder (not links, not names starting
with a dot) are written next to the program under the same folder name, and the build says where. Start
the program from the folder that holds them.

| Target | Runs on |
|---|---|
| `linux-arm64` (default on an arm64 Linux; `android-arm64` is another name for it) | Linux on arm64, and the same file on an arm64 Android phone (Termux or `adb`) |
| `linux-x86_64` (default on an x86-64 Linux; `linux-x86` is an older name for it) | Linux on x86-64 |
| `macos-arm64` (default on a Mac with Apple silicon) | a Mac with Apple silicon |

The `linux-x86_64` program has the same operations as the arm64 one: each operation the model chose is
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
