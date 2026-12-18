# Reference

The tool, its options, exit codes, files and settings, as they are in this release. Everything here
was checked against the program. For the language itself read `docs/language-guide.md`. For every
setting and its default read `docs/settings.md`. For what the three kinds of answer look like read `docs/errors.md`.

## The `neno` command

```
neno new   NAME
neno build FILE.neno [-o OUT] [--model W.nmw] [--show] [--explain] [--yes] [--jobs N]
                     [--target android-arm64 [--cc NDK_CLANG] [--sqlite-c sqlite3.c]]
neno run   FILE.neno [--model W.nmw] [--log] [--time SECS|0] [--forever] [--watch] [--direct]
neno dev   FILE.neno
neno info  W.nmw
neno selftest W.nmw GOLDEN
neno help | --help | -h
neno --version
```

`neno help` prints this usage. A command followed by `--help` or `-h` prints it too. An unknown
command prints the usage on standard error and exits 2. There is only one source file per command.

### `neno new`

`neno new NAME` creates the folder `NAME` in the folder you are in, with `app.neno` (a greeting and a table of
notes with a list route and an add route), `public/index.html` (a page that uses them), `README.md` and
`.gitignore`. The name is letters, digits, `-` and `_`. If `NAME` already exists the command stops with one line
and changes nothing. It prints the next two commands: `cd NAME`, then `neno run app.neno`.

### `neno build`

Compiles a source file into one native program.

| Option | What it does |
|---|---|
| `-o OUT` | Name of the program. Default: the source file name without `.neno`, in the folder you are in. |
| `--model W.nmw` | Use this model file for this command. See "Which model file" below. |
| `--show` | After each line, print what the model compiled it to, in plain words: the code pieces in order, the strings, and any child units. |
| `--explain` | After the reading of each line, print how sure the model was (the lowest confidence, where, and how many output tokens were under 90 percent). It only displays. It never changes the output. |
| `--yes` | Accept readings the build would otherwise ask about (a line the model rewrote, or one it was unsure of). Accepted lines are remembered in the lock file. |
| `--jobs N`, `-j N` | Cores the model may use to read lines. Default: half the cores of the machine (at least 1). `NENO_JOBS` sets the same. The flag wins. It is never more than the machine has or than there are lines to read. |
| `--lines` | Use the line by line path. Model files marked `NENOW2` or later always do, so with the current model you do not need it. |
| `--target android-arm64` | Build an Android arm64 program (a static Linux program) instead of one for this machine. `--target native` is the default. Needs the Android NDK and the SQLite amalgamation, see below. |
| `--cc PATH` | The NDK clang to use for `--target android-arm64`. |
| `--sqlite-c PATH` | The `sqlite3.c` file of the SQLite amalgamation to compile in for `--target android-arm64`. |

The options `--log`, `--time`, `--forever`, `--watch` and `--direct` are also accepted by `build`
because the options are read in one place, but they only mean something to `neno run`.

What a build prints:

- `neno: N blocks, model PATH (P parameters)` first.
- `neno: reading N new distinct line(s) on J of C core(s); the rest are cached or repeats` when
  lines are new to the model.
- One line per source line: `line 9: ok (56 bytes of code, 12 ms)`, or `cached` when the line cache
  had the reading. Notes about tables and chains read piece by piece.
- `built OUT` at the end, or the lines that stopped the build (see `docs/errors.md`).

<img src="img/build.svg" alt="A real build of examples/hello.neno: three source lines on the left, each with the line the tool prints (ok, bytes of code, cached or milliseconds), and the hex bytes the model emitted on the right." width="800">

A build also warns, without stopping, when there is no `serve on port` sentence (`the program will
stop when it starts`) and when a route is defined twice (`the first one that replies wins`).

The same source, lock file, model and shell version give the same code for each line on the same
type of machine. The finished file also depends on your C compiler, the SQLite library of the
system and the output name, so two builds are not promised to match byte for byte.

### `neno run`

Builds into a private folder (mode 0700, removed at the end) and runs the program.

| Option | What it does |
|---|---|
| `--time SECS` | Stop the program after this many seconds. Default 60. `--time 0` means until you press Ctrl-C. |
| `--forever` | Run until you press Ctrl-C. |
| `--direct` | Run without the sandbox. See below. |
| `--log` | Start the program with `--log`: one line per request on standard output, `METHOD PATH -> STATUS  route ROUTE  N us`. |
| `--watch`, `-w` | Rebuild when the source file is saved, and restart the program with the new build. If a rebuild fails the previous version keeps running. |

All the `build` options (for example `--model`, `--yes`) work with `run` too, except `--target`:
`neno run` builds for this machine.

The sandbox is for `neno run` (macOS):

- It blocks network connections other than to this machine, and writes outside a scratch folder.
- Reads are allowed.
- The database lives in memory while sandboxed.

With `--direct` there is no sandbox, the program listens on every network interface unless you set
`NENO_BIND`, and `NENO_DB` puts the database in a file. A program you built with `neno build` and
deploy runs as a normal process. `docs/safety.md` explains what the sandbox covers.

### `neno dev`

`neno dev FILE.neno` is `neno run FILE.neno --watch --forever`: it runs until Ctrl-C and rebuilds
whenever the file is saved. It runs sandboxed. It takes the same options.

### `neno info` and `neno selftest`

`neno info W.nmw` prints the shape of a model file, for example
`d=64 layers=10 heads=4 vocab=265 ctx=2048 params=504704`. `neno selftest W.nmw GOLDEN` runs recorded
cases through the engine and prints how many were identical to the training program. They are for
people who work on models. Both exit 0 on success, 1 when a selftest case differs.

### `neno --version`

Prints `neno 0.1.1` (also `-V` and `version`).

## Exit codes

| Code | Meaning |
|---|---|
| 0 | `build`: built. `run`: the program ended and exited 0. `help`, `--version`, `info`: fine. |
| 1 | `build`, `run` or `dev`: the build stopped before writing a program, because a line needs your answer or a check caught a wrong reading. Nothing was built. |
| 2 | The command could not do its job: bad option, missing file, no model file, unreadable model file, link failure, source that cannot be split into lines (for example a wrong indent). The message is on standard error, starting `neno:`. |
| 124 | `run` stopped the program because the time given by `--time` ran out (the sandbox and `--direct` both use this). |
| other | `run` returns the exit status of the program when it ends on its own. See "Exit codes of a built program" below. |

The messages are plain text on standard output (build progress and questions) and standard error
(`neno:` errors).

## The model file

`NENO_MODEL`, `--model` and the installed `default.nmw` pick the model, in this order:

1. `--model W.nmw`,
2. the `NENO_MODEL` environment variable,
3. `~/.neno/models/default.nmw` (`NENO_HOME` moves `~/.neno`).

If a file named by `--model` or `NENO_MODEL` does not exist, the command stops with exit 2 and
does not fall back to the next place. With no model at all it says where it looked and how to get
one. The place the model is published is `https://huggingface.co/slm4apps/Neno`.

A `.nmw` file is plain little endian binary, not a pickle or any format that can run code. It holds:

- a marker: `NENOW1` to `NENOW7`, then a newline. The later markers say which naming scheme the
  model was trained on; the shell reads the line by line scheme from `NENOW2` onward;
- five 32 bit numbers: width, layers, heads, vocabulary size and context length;
- the weights as 32 bit floats in a fixed order.

The loader checks the marker, checks that the header describes exactly the number of bytes that
follow, and only then reads the weights. A damaged, cut short or foreign file gives a one line
message and exit 2, never a crash. The engine is plain Rust with no dependencies. The model
reads your lines one at a time. A line that does not fit in the context length stored in the
model file gets the message "this line is too long for the model"; split the line.

## Words that cannot be names

The words of the language cannot be used as the name of a table, a field, a held value or a parameter. A line that does
is not read and no program is built. The words are:

`the a an in with and is to of if or not there none all new body header path query each for otherwise it as from whose than
more less must have missing empty contains number time true false unique defaulting starts at least most matches bearer
token setting error among descending everything followed files length bits byte bytes buffer argument first file program
current`

The same list is the `reserved` line of `lang/grammar`.

## Sizes to know

| What | Size |
|---|---|
| One line of a program | up to the model's context length, 2,048 tokens (`neno info` shows it) |
| Text values and statements in a block | any length, any number |
| Table and column names | 47 characters |
| Held names (`the item`, `the todos`) | 31 characters |
| Default value of a field | 63 characters |
| Columns in a table | 2,000 |

## Files a build uses

| File | What it is |
|---|---|
| `FILE.neno.lock` | Next to your source: the lines you accepted with `--yes`, for this model. Each row is two hexadecimal numbers: the model's identity and a hash of the named line. A different model, or an edited line, asks again. It is a plain text file you can commit. Delete it to be asked again. |
| `~/.neno/cache/lines-ID.bin` | The line cache of one model: what the model read for each distinct line. It speeds builds up and can never change what a build produces. |
| `~/.neno/cache/runtime-KEY.o` | The compiled runtime, kept per runtime text, compiler and machine type. |
| `~/.neno/models/default.nmw` | The installed model. |
| `~/.neno/bin/`, `~/.neno/tools/` | The shell and the sandbox. |

Set `NENO_NO_CACHE=1` to turn all caches off. A missing or damaged cache is never an error: the
work is done again.

## The build output

A build links one executable, with the C runtime (HTTP, JSON, storage, passwords and tokens), the
SQLite library and your compiled lines. If the source has `serve the files in "folder"`, every file
under that folder (not links, not names starting with a dot) is placed inside the program as data.
The program needs no other file to run, apart from the SQLite library of the system on macOS. An
Android build has SQLite compiled in.

| Target | Needs | Runs on |
|---|---|---|
| native (default) | macOS on Apple silicon, a C compiler (`clang`) | the same Mac |
| `android-arm64` | the Android NDK (found from `ANDROID_NDK_HOME`, `ANDROID_HOME`, `ANDROID_SDK_ROOT` or the usual SDK folders, or give `--cc`), and `sqlite3.c` (give `--sqlite-c`, or put it in `~/.neno/vendor/sqlite3.c`) | an arm64 Android phone (Termux or `adb`) |

## Exit codes of a built program

Besides 0 and any status your handler chooses to end with, the program itself uses these, each with
one line on standard error saying why:

| Code | Meaning |
|---|---|
| 64 | A command line option it does not know. The only option is `--log`. What follows `--` is not an option: it is the program's own arguments (`the argument 1`, `the argument 2`, and so on). |
| 70 | The runtime and the compiled lines are from different versions (ABI mismatch), or a line asks for something this runtime does not have. |
| 71 | It could not listen on the address and port (for example the port is in use). |
| 72 | The source has neither a `serve on port` sentence nor a `when the program starts` block. Also: more than 256 phrases, or a `make a buffer` at program level whose size is not from 0 to `NENO_MAX_BUFFER`. |
| 73 | The port is not between 1 and 65535. |
| 75 | Out of memory at start, or the system's random source cannot be read. It never falls back to guessable values. |
| 76 | More `before` rules than `NENO_MAX_BEFORES` allows. It does not start without all of them. |
| 77 | `NENO_SECRET` is set but shorter than `NENO_MIN_SECRET` (default 16 bytes). |

A program with a `when the program starts` block runs the block, then exits 0 when it has no `serve on port` sentence (with one, it serves afterwards). A step of the block that fails ends it with exit 1, and `stop with the error V and N` ends it with exit N (1 to 255; anything else gives 1) after printing V on standard error.

## Environment variables

Settings of a built program are read once at start. A bad value (not a whole number, zero,
negative, over the largest allowed, or for `NENO_BIND` not an IPv4 address) prints one line on
standard error and the default is used.

### Sizes, times and tuning

Every setting (body size, header size, URL length, time settings, token life, password rounds,
database lock wait, and the rest), with its default and the answer a client gets, is in
`docs/settings.md`. This includes `NENO_BIND`, `NENO_MAX_BODY`, `NENO_TIMEOUT_SECS`,
`NENO_REQUEST_SECS`, `NENO_TOKEN_DAYS`, `NENO_MIN_SECRET`, `NENO_DB_JOURNAL` and `NENO_DB_SYNC`.
It is not repeated here.

### Other settings of a built program

| Variable | Meaning |
|---|---|
| `NENO_DB` | The database file. If it is not set the file is `neno.db` in the folder the program starts in. `:memory:` gives a throw away database. If the file cannot be written, the program says so on standard error and keeps the data in memory only. |
| `NENO_FILES` | The folder the file sentences work in (`read the bytes of the file`, `write ... to the file`). Default: the folder the program starts in. A path that starts with `/` or has a `..` part is refused. |
| `NENO_MAX_BUFFER` | Bytes in one buffer. Default 67108864 (64 MiB), largest 2147483648. A larger `make a buffer` fails the step. |
| `NENO_MAX_LOOP` | Passes of one `for each`. Default 16777216, largest 1099511627776. A loop that would run past it fails the step with a message. |
| `NENO_SECRET` | The key that signs tokens. Unset: a random key is made for each run, one line on standard error says so, and everyone is logged out when the program restarts. Set: it must be at least `NENO_MIN_SECRET` bytes or the program stops with exit 77. Only the first `NENO_MAX_SECRET` bytes are used (64 by default) and a longer one prints a note. Use a long random value. |

### Settings of the `neno` tool

| Variable | Meaning |
|---|---|
| `NENO_MODEL` | Path of the model file when `--model` is not given. |
| `NENO_HOME` | The install folder, instead of `~/.neno`. Holds `bin`, `tools`, `models`, `cache` and `vendor`. |
| `NENO_JOBS` | Cores for reading lines, instead of half the machine. `--jobs` wins. |
| `NENO_NO_CACHE` | `1` turns the line cache and the runtime cache off. |
| `NENO_TARGET`, `NENO_CC`, `NENO_SQLITE_C` | The same as `--target`, `--cc` and `--sqlite-c`. The flags win. |
| `ANDROID_NDK_HOME`, `ANDROID_HOME`, `ANDROID_SDK_ROOT` | Where to look for the Android NDK. |

## `install.sh`

```
./install.sh [--model WEIGHTS.nmw] [--bin DIR] [--uninstall] [--help]
```

Builds the shell with `cargo`, copies the sandbox tools, installs the model as
`~/.neno/models/default.nmw`, and links `neno` into `~/.local/bin` (or `DIR`). `--uninstall` removes
the link and the `bin`, `tools`, `models`, `cache` and `vendor` folders inside `NENO_HOME`, and
nothing else. The host is macOS on Apple silicon.
