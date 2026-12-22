# Settings

Every setting of a built Neno program and of the `neno` tool, with its default. Settings for people who work on
Neno itself are at the end, apart from the others.

- Settings of a built program are environment variables, read once when the program starts.
- With no settings the program uses the defaults below.
- The README lists common settings; the complete table is below.

Example: `NENO_HOST=127.0.0.1 NENO_PORT=9000 NENO_DB=app.log ./app`

## Settings of a built program

| Setting | Default | What it sets |
|---|---|---|
| `NENO_PORT` | the port in the source | port to listen on; when set it wins over the number in `serve on port` |
| `NENO_HOST` | `0.0.0.0` (all interfaces) | the IPv4 address to listen on, for example `127.0.0.1` for this machine only |
| `NENO_DB` | `store.log` in the folder you start the program in | the data file: one append-only file shared by all persistent tables. Give a name relative to the folder you start the program in |
| `NENO_FILES` | the folder you start the program in | the folder `read the bytes of the file` reads from and `write ... to the file` writes into |
| `NENO_SECRET` | random for each run | the key that signs tokens; the first 64 bytes are used |
| `NENO_TOKEN_DAYS` | 30 | how many days a signed token lasts |
| `NENO_PBKDF_ITERATIONS` | 10000 | password hashing rounds for new hashes |
| `NENO_MIN_SECRET` | 16 | least bytes of `NENO_SECRET`. A shorter secret stops the program at start with exit 77 and a message that says why. Whole numbers from 1 to 1048576 |
| `NENO_MAX_PASSWORD` | 1024 | most bytes of a password that `hash` or `matches` takes: a longer one is answered 422 "the password is too long (over N bytes)" when hashing, and does not match when checking. 1 to 1048576 |
| `NENO_MAX_ROWS` | not set | most rows one `find all` returns; the list is cut at the cap. 1 to 1073741824 |
| `NENO_STATIC_MAX_AGE` | not set | seconds a browser may keep a served file (`Cache-Control: public, max-age=N`); not set means `Cache-Control: no-cache`. 1 to 31536000 |
| `NENO_BACKLOG` | 128 | connections waiting to be accepted. 1 to 1048576 |
| `NENO_MAX_MEMORY` | not set (no limit of Neno's own) | the most memory the program may use, written as a whole number with an optional unit: `K`, `M`, `G` or `T` (powers of 1024; a small letter works too), for example `64M` or `2G`. It is rounded up to a whole MiB. Not set, `0` or not a number means no limit. When the program needs more it stops (exit 72, see `docs/reference.md`) |
| `NENO_MAX_BUFFER` | 67108864 (64 MiB) | most bytes `read the bytes of the file` reads; a bigger file gives no value. 1 to 2147483648. It does not limit `make a buffer of N bytes` (see below) |

- A value that is not a whole number in the range is ignored and the default is used.
- The secret is checked when a program that serves starts.
- If the data file cannot be opened the program says so on standard error and stops.
- Without `NENO_SECRET` everyone is logged out each time the program restarts. Set it for anything real
  (`docs/production.md`).
- The files named by `serve the files in "folder"` are read from that folder, relative to the folder you
  start the program in.

## Limits that are fixed

These are the same in every program. They are not settings.

| What | Limit | Answer a client gets |
|---|---|---|
| Request body | 1,048,576 bytes | 413 |
| Request line and headers | 16,383 bytes, 128 headers | 431 |
| Path and query | 2,046 bytes | 414 |
| A request body sent in chunks | not supported, send a `Content-Length` | 501 |
| A request that does not arrive in time | 30 seconds from the first byte | 408 |
| All tables together (rows in the data file and in memory) | 8,388,608 bytes. A bigger data file stops the program at start | an `add` or `update` that does not fit gets the answer for a store that said no (500) |
| Rows ever added to the tables of one program | 65,536, deleted rows included | the program stops |
| A list of rows | 4,194,304 bytes | the program writes one line to standard error and ends with exit 73 |
| A reply | 4,194,304 bytes | the answer is a short 500 with the text `the reply is too large`, and the program goes on |
| Everything queued by `start ... in the background` | 4,194,304 bytes of names and values over the life of the program | the program stops |
| The memory of a program as a whole | set with `NENO_MAX_MEMORY`; without it, no limit of Neno's own: it is what the operating system gives (`docs/production.md`) | a program that cannot open more memory writes one line to standard error and ends with exit 72; the system ends one that uses the machine's memory with signal KILL |

## Settings of earlier releases that are not settings now

These names were settings once. They do nothing now, and this is what each became.

| Old setting | Now |
|---|---|
| `NENO_MAX_LOOP` | not restored. The passes of `for each` and `repeat while` are counted by the instruction groups the model writes, not by a phrase of a plugin, so there is no place to count them without changing a group. A loop runs until it ends; use `--time` or a signal to stop a program that loops for ever. |
| `NENO_MAX_BUFFER` on `make a buffer of N bytes` | not restored for the same reason: the buffer group has one fixed ceiling (sizes of 2^47 bytes and more stop the program) and no setting. Only the file read has the setting. |
| `NENO_MAX_STACK`, `NENO_MAX_HELD` | not needed. A 0.2 handler holds its values in named slots of its own frame, with no table to fill; the only limit is the program stack, 8 MiB. |
| `NENO_MAX_JSON_VALUES` | not needed. 0.2 keeps no table of the values already quoted; a value carries its own kind. |
| `NENO_MAX_BEFORES` | not needed. The `before` rules are lines of a table the linker writes into the program, with no count to exceed. |
| `NENO_MAX_PARAMS` | fixed: the names and values of the `:name` parts of one route share 4,096 bytes; a route that would need more never matches (as 0.1.1 did past its cap). The path itself is at most 2,046 bytes, so this is only reached with very long parameter names. |
| `NENO_MAX_REPLY_HEADER_BYTES` | fixed: 8,192 bytes together for the headers a handler sets; a header that does not fit is left out (as 0.1.1). |
| `NENO_MAX_CORS_ORIGIN` | fixed: the three `allow requests from` header lines share 1,024 bytes, which leaves about 880 for the origin. A longer origin stops the program at start with a message (0.1.1 cut it). |
| `NENO_MAX_SECRET` | fixed at 64 bytes; a longer `NENO_SECRET` is announced on standard error at start. |

## Settings of the `neno` tool that are no longer read

These were removed in 0.2.2. When one of them is set, even to an empty value, `neno` stops with a message
that names the replacement and exits with code 2, so a script that still sets it is noticed.

| Removed setting | Use instead |
|---|---|
| `NENO_NO_UPDATE_CHECK` | `NENO_UPDATE_CHECK=off`, or leave it unset to keep the update check on. |
| `NENO_NO_CACHE` | `NENO_CACHE=off`, or leave it unset to keep the cache on. |
| `NENO_TARGET` | `--target` on `neno build`. |

## Settings of the `neno` tool

| Setting | What it sets |
|---|---|
| `NENO_HOME` | the install folder, instead of `~/.neno` |
| `NENO_MODEL` | the model file when `--model` is not given; not set means the model of the running version (`docs/reference.md`, "The model file") |
| `NENO_TEMPLATES` | the folder of the starter files that `neno new` copies; not set means `templates/new` of the running version |
| `NENO_PLUGINS` | the folder searched first for `use the NAME plugin` (same as `--plugins`) |
| `NENO_UPDATE_CHECK` | `off` turns off the one line after a build that says a newer release exists (it shows at most once a day); unset or `on` keeps it (the default). |
| `NENO_JOBS` | cores used to read lines, instead of half the machine (`--jobs` wins) |
| `NENO_SANDBOX` | `off` (also `0`, `no`, `false`) runs every `neno run`, `neno dev` and `neno test` without the sandbox; unset or `on` turns it back on (the default). On Linux, `plain` keeps the sandbox's time limit and scratch folder without `bwrap`. See `docs/safety.md`, "Turning the sandbox off" |
| `NENO_CACHE` | `off` builds without the line cache (`~/.neno/cache/lines-ID.bin`, or `NENO_HOME/cache`): every line is read by the model again, nothing is read from or written to the cache, and one line says so; unset or `on` uses it (the default). The cache never changes what a build produces; to clear it, delete the `cache` folder (it is made again) |
| `NENO_LOCK` | `off` (also `0`, `no`, `false`) turns the lock file off for every `neno build`, `neno run`, `neno dev` and `neno test`: nothing is read or written, so the build is not pinned; unset or `on` turns it back on (the default). `--no-lock` does the same for one command. See `docs/reference.md`, "Lock files" |

`NENO_SANDBOX`, `NENO_LOCK`, `NENO_UPDATE_CHECK` and `NENO_CACHE` take the same words: `off` (also `0`, `no`, `false`) or `on` (also `1`, `yes`, `true`); unset means the default, on. Any other value stops the command with a message that names these values; the one
exception is `NENO_SANDBOX=plain` on Linux, described above.

Options for one command are flags, not settings: `--time SECONDS` (`--time 0` runs until Ctrl-C; `--forever` is another name for it), `--direct` (no sandbox), `--no-lock`, `--repin` and `--forget-yes`. They are in `docs/reference.md`, under `neno build` and `neno run`.

The settings of the installer (`NENO_HOME`, `NENO_VERSION`, `NENO_NO_MODIFY_PATH`) and its `--model PATH` option for a local
model file are in `README.md` under "Other ways to install".

## Settings for people who work on Neno

These point the `neno` tool at parts of a build of Neno itself. An installed release finds all of them on its own.

| Setting | What it sets |
|---|---|
| `NENO_ASSETS` | the folder of `native.txt` and the other files the compiler uses, instead of `assets/` of the running version |
| `NENO_BUILD_TOOL` | the build program, instead of `bin/neno-build` of the running version |
| `NENO_ENGINE` | the engine program, instead of `bin/neno-engine` of the running version |
| `NENO_RELEASE_BASE` | a folder that `neno update`, `neno versions` and the installer use instead of the release server; meant for tests (`docs/reference.md`) |
