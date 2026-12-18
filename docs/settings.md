# Settings

Every setting of a built Neno program and of the `neno` tool, with its default.

- Runtime settings are environment variables, read once when the program starts.
- With no settings the program uses the defaults below.
- A bad value (not a whole number, zero, negative, over the largest value, or not an address for
  `NENO_BIND`) prints one line on stderr and the default is used.
- The same table is in `README.md` under "Settings".

Example: `NENO_MAX_BODY=10000000 NENO_TIMEOUT_SECS=30 NENO_BIND=127.0.0.1 ./app`

## Runtime settings

| Setting | Default | Largest value | What it sets | Answer a client gets |
|---|---|---|---|---|
| `NENO_MAX_BODY` | 1048576 | 1073741824 | request body bytes | 413 |
| `NENO_MAX_HEADER_BYTES` | 16384 | 67108864 | request line plus headers, bytes (the buffer is allocated at this size) | 431 |
| `NENO_MAX_HEADERS` | 128 | 1048576 | number of request headers | 431 |
| `NENO_MAX_URL` | 2048 | 1048576 | request path and query, bytes (one less is usable) | 414 |
| `NENO_MAX_PARAMS` | 32 | 65536 | `:name` parameters in one route | the route never matches |
| `NENO_MAX_REPLY_HEADER_BYTES` | 2048 | 16777216 | reply headers a handler sets (header, redirect, CORS, Allow), bytes together | a header that does not fit is left out |
| `NENO_MAX_ROWS` | not set | 1073741824 | rows one `find all` returns | the list is cut at the cap |
| `NENO_BACKLOG` | 128 | 1048576 | connections waiting to be accepted | the system refuses more |
| `NENO_TIMEOUT_SECS` | 5 | 86400 | read and write time for one client socket | the connection is dropped |
| `NENO_BIND` | 0.0.0.0 | | IPv4 address the program listens on (all interfaces by default) | |
| `NENO_TOKEN_DAYS` | 30 | 36500 | life of a signed token | the token stops being accepted |
| `NENO_MAX_SECRET` | 64 | 1048576 | bytes of `NENO_SECRET` that are used | the rest is ignored, and one line on stderr at start says so |
| `NENO_PBKDF_ITERATIONS` | 10000 | 1000000 | password hashing rounds for new hashes (older hashes keep their own count) | |
| `NENO_MAX_CORS_ORIGIN` | 256 | 1048576 | bytes of the `allow requests from` origin | cut |
| `NENO_DB_BUSY_MS` | 2000 | 3600000 | how long a database call waits for a lock | the call fails |
| `NENO_DB_JOURNAL` | unset (SQLite: `delete`) | `delete`, `truncate`, `persist`, `memory`, `wal`, `off` | how SQLite journals a commit; `wal` makes commits much cheaper | a value that is not in the list is reported and ignored |
| `NENO_DB_SYNC` | unset (SQLite: `full`) | `full`, `normal`, `off` | how a commit is forced to disk; `full` forces every commit, `normal` and `off` are faster (with `wal`, `normal` keeps the file consistent) | a value that is not in the list is reported and ignored |
| `NENO_MAX_STACK` | 16 | 65536 | values a handler holds at once while evaluating | the request fails with 500 |
| `NENO_MAX_HELD` | 24 | 65536 | names held per request (`the item`, `the todos`, ...) | the request fails with 500 |
| `NENO_MAX_JSON_VALUES` | 256 | 16777216 | JSON values remembered per request so replies are not quoted twice | the value is quoted as text |
| `NENO_MAX_BEFORES` | 256 | 1048576 | `before` rules in one program | the program does not start (a dropped rule could be an access check) |
| `NENO_REQUEST_SECS` | 60 | 86400 | total time to read one request, and the same again to write its reply (`NENO_TIMEOUT_SECS` restarts on every byte, so one byte every few seconds held the only worker for ever) | 408 when reading, the connection is dropped when writing |
| `NENO_MAX_PASSWORD` | 1024 | 1048576 | bytes of a password that `hash` or `matches` takes | 422 "the password is too long" when hashing, no match when checking |
| `NENO_MIN_SECRET` | 16 | 1048576 | least bytes of `NENO_SECRET` | the program does not start (exit 77) and says why |
| `NENO_STATIC_MAX_AGE` | not set | 31536000 | seconds browsers may keep a served file; not set means `Cache-Control: no-cache` (every file also has `X-Content-Type-Options: nosniff`) | |
| `NENO_FILES` | `.` (the folder the program starts in) | | the folder the file sentences (`read the bytes of the file`, `write ... to the file`) work in; a path with a leading `/` or a `..` part is refused | the step fails with a message on stderr |
| `NENO_MAX_BUFFER` | 67108864 (64 MiB) | 2147483648 | bytes in one buffer (`make a buffer of N bytes`) | the step fails with a message on stderr |
| `NENO_MAX_LOOP` | 16777216 | 1099511627776 | passes of one `for each` | the step fails with a message on stderr |

Also settings: `NENO_DB` (database file), `NENO_SECRET` (token key) and `--log`.

## Tool settings

| Setting | What it sets |
|---|---|
| `neno run --time SECONDS` | how long `neno run` keeps the program up (default 60 s); `--time 0` or `--forever` runs until Ctrl-C |
| `neno run --direct` | runs the built program directly; without it `neno run` uses the sandbox |
