# Settings

Every setting of a built Neno program and of the `neno` tool, with its default.

- Settings of a built program are environment variables, read once when the program starts.
- With no settings the program uses the defaults below.
- The same table is in `README.md` under "Settings".

Example: `NENO_HOST=127.0.0.1 NENO_PORT=9000 NENO_DB=app.log ./app`

## Settings of a built program

| Setting | Default | What it sets |
|---|---|---|
| `NENO_PORT` | the port in the source | port to listen on; when set it wins over the number in `serve on port` |
| `NENO_HOST` | `0.0.0.0` (all interfaces) | the IPv4 address to listen on, for example `127.0.0.1` for this machine only |
| `NENO_DB` | `store.log` in the folder you start the program in | the data file, one append-only file for all tables. Give a name relative to the folder you start the program in |
| `NENO_FILES` | the folder you start the program in | the folder `read the bytes of the file` reads from and `write ... to the file` writes into |
| `NENO_SECRET` | random for each run | the key that signs tokens; the first 64 bytes are used |
| `NENO_TOKEN_DAYS` | 30 | how many days a signed token lasts |
| `NENO_PBKDF_ITERATIONS` | 10000 | password hashing rounds for new hashes |
| `NENO_MIN_SECRET` | 16 | least bytes of `NENO_SECRET`. A shorter secret stops the program at start with exit 77 and a message that says why. Whole numbers from 1 to 1048576 |
| `NENO_MAX_PASSWORD` | 1024 | most bytes of a password that `hash` or `matches` takes: a longer one is answered 422 "the password is too long (over N bytes)" when hashing, and does not match when checking. 1 to 1048576 |
| `NENO_MAX_ROWS` | not set | most rows one `find all` returns; the list is cut at the cap. 1 to 1073741824 |
| `NENO_STATIC_MAX_AGE` | not set | seconds a browser may keep a served file (`Cache-Control: public, max-age=N`); not set means `Cache-Control: no-cache`. 1 to 31536000 |
| `NENO_BACKLOG` | 128 | connections waiting to be accepted. 1 to 1048576 |
| `NENO_IDLE_SECS` | 300 | seconds a connection taken over with `take over the connection` may see no reading or writing before it is shut down |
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
| `NENO_MAX_LOOP` | not restored. The passes of `for each` and `repeat while` are counted by the instruction groups the model writes, not by a phrase of the runtime, so there is no place to count them without changing a group. A loop runs until it ends; use `--time` or a signal to stop a program that loops for ever. |
| `NENO_MAX_BUFFER` on `make a buffer of N bytes` | not restored for the same reason: the buffer group has one fixed ceiling (sizes of 2^47 bytes and more stop the program) and no setting. Only the file read has the setting. |
| `NENO_MAX_STACK`, `NENO_MAX_HELD` | not needed. A 0.2 handler holds its values in named slots of its own frame, with no table to fill; the only limit is the program stack, 8 MiB. |
| `NENO_MAX_JSON_VALUES` | not needed. 0.2 keeps no table of the values already quoted; a value carries its own kind. |
| `NENO_MAX_BEFORES` | not needed. The `before` rules are lines of a table the linker writes into the program, with no count to exceed. |
| `NENO_MAX_PARAMS` | fixed: the names and values of the `:name` parts of one route share 4,096 bytes; a route that would need more never matches (as 0.1.1 did past its cap). The path itself is at most 2,046 bytes, so this is only reached with very long parameter names. |
| `NENO_MAX_REPLY_HEADER_BYTES` | fixed: 8,192 bytes together for the headers a handler sets; a header that does not fit is left out (as 0.1.1). |
| `NENO_MAX_CORS_ORIGIN` | fixed: the three `allow requests from` header lines share 1,024 bytes, which leaves about 880 for the origin. A longer origin stops the program at start with a message (0.1.1 cut it). |
| `NENO_MAX_SECRET` | fixed at 64 bytes; a longer `NENO_SECRET` is announced on standard error at start. |

## Settings of the `neno` tool

| Setting | What it sets |
|---|---|
| `NENO_HOME` | the install folder, instead of `~/.neno` |
| `NENO_MODEL` | the model file when `--model` is not given |
| `NENO_PLUGINS` | the folder searched first for `use the NAME plugin` (same as `--plugins`) |
| `NENO_NO_UPDATE_CHECK` | `1` turns off the one line after a build that says a newer release exists (it shows at most once a day) |
| `NENO_JOBS` | cores used to read lines, instead of half the machine (`--jobs` wins) |
| `NENO_NO_CACHE` | `1` turns the line cache off |
| `NENO_TARGET` | the machine to build for: `linux-arm64`, `linux-x86` or `macos-arm64` (same as `--target`) |
| `neno run --time SECONDS` | how long `neno run` keeps the program up (default 60); `--time 0` or `--forever` runs until Ctrl-C |
| `neno run --direct` | runs the built program without the sandbox |

The settings of the installer (`NENO_HOME`, `NENO_NO_MODIFY_PATH`, `NENO_MODEL`) are in `README.md` under "Other ways to install".
