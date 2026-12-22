# Neno tests: feature and test file

Every new feature adds a row here. `make test` runs the `.test.neno` files (`tests/run.sh`); the scripts in `tests/cli/` and
`tests/http/` say what they need in their first lines.

| Feature | Test file |
|---|---|
| remember, top level values, join, missing values, phrase scope | `tests/values.test.neno` |
| calculate (plus, minus, times, divided by, remainder), exact decimals as text, divide by 0, round, bits, comparisons | `tests/calculate.test.neno` |
| if and otherwise, one line if, all tests, missing | `tests/conditions.test.neno` |
| for each from and to, repeat while, for each over a buffer, nesting | `tests/loops.test.neno` |
| define, give back, do, recursion, buffers passed to phrases | `tests/define.test.neno` |
| buffers, byte at, put the byte, length, part of | `tests/buffers.test.neno` |
| lists (count, item, empty, not a list) | `tests/lists.test.neno` |
| json plugin (fields, escapes, null, duplicates, nested) | `tests/json.test.neno` |
| text and bytes plugins (contains, starts, lowercase, slug, position, part, first of) | `tests/text.test.neno` |
| crypto (sha256, hmac, base64, base64url) | `tests/crypto.test.neno` |
| login (pbkdf2 hash, matches, signed tokens, expiry, forged tokens) | `tests/login.test.neno` |
| store plugin (tables: add, find, update, remove, unique, reopen) | `tests/store.test.neno` |
| store plugin: write time with many rows, unique checks through the hash index | `tests/store_write_time.test.neno` |
| store plugin: the row limit is refused cleanly and the full store opens again | `tests/store_row_limit.test.neno` |
| store plugin: lookups by a unique text field go through the hash index | `tests/store_read_time.test.neno` |
| store plugin: open compacts a long log and keeps rows, ids and unique values | `tests/store_compact_open.test.neno` |
| proc plugin: reading large child output, and its memory use | `tests/proc_read_big.test.neno`, `tests/proc_read_memory.sh` |
| request and reply plugins (HTTP parsing, reply bytes, error body) | `tests/request_reply.test.neno` |
| system plugin (files, refused paths) | `tests/system.test.neno` |
| terminal plugin buffer phrases (fill, put, number, random; no terminal) | `tests/terminal.test.neno` |
| start step files and settings: write to a file, write the first N bytes, read the bytes of a file, the setting, the argument | `tests/files_settings.test.neno` |
| names of the built-in routines kept apart from the names of a program | `tests/runtime_names.test.neno`, `tests/runtime_names_same_unit.test.neno` |
| the instruction group table of every target (`assets/native.txt`) | `tests/native_data.test.neno` |
| plugins: random input to the plugin phrases | `tests/fuzz_plugins.test.neno` |
| routes, replies, status codes, headers, validation, before every request, log | `tests/http/routes.sh` |
| tables over HTTP (ids, restart, kept in memory, signup, login, tokens, owner-only notes) | `tests/http/tables.sh` |
| request limits and served files | `tests/http/settings_static.sh` |
| served files: types, headers, hidden files, links, `..`, routes beside files | `tests/http/static.sh` |
| a file replied as bytes, zero bytes included | `tests/http/reply_bytes.sh` |
| `remove everything from`, the setting in a route, the argument, file writes | `tests/http/restored_a.sh` |
| busy port, `--log`, `NENO_MIN_SECRET`, `NENO_BACKLOG` | `tests/http/restored_b.sh` |
| `NENO_MAX_PASSWORD`, `NENO_MAX_ROWS`, `NENO_STATIC_MAX_AGE`, `NENO_MAX_BUFFER` | `tests/http/restored_c.sh` |
| sentences of the example apps (redirect, increase, random code, slug, show page, sort, allow requests from) | `tests/http/sentences.sh` |
| `neno new` | `tests/http/new_cmd.sh` |
| command line: version, help, exit codes, messages, lock file, cached build, same bytes twice, `neno info`, `neno test` | `tests/cli/cli.sh` |
| `--boxy` on `neno build` and `neno test` | `tests/cli/boxy_flag.sh`, `tests/cli/boxy.py` |
| lock file switches (`--no-lock`, `NENO_LOCK`, `--repin`, `--forget-yes`) | `tests/cli/lock_switch.sh` |
| reserved words used as names | `tests/cli/reserved.sh` |
| sandbox: writes and network | `tests/cli/sandbox.sh` |
| sandbox switches (`--direct`, `NENO_SANDBOX`) | `tests/cli/sandbox_switch.sh` |
| the argument of a program | `tests/cli/argument.sh` |
| background tasks | `tests/cli/background.sh` |
| memory limit (`NENO_MAX_MEMORY`) | `tests/cli/memory.sh` |
| versions side by side, `neno update`, `versions`, `use`, `remove`, checksums, project pin and `--repin`, update notice, `install.sh --version` | `tests/cli/updates.sh` |
| the same commands, checked against the documents | `tests/cli/updates_from_docs.sh` |
| `neno lint` | `tests/cli/lint.sh` |
| the `neno` command line, the same output as the previous shell | `tests/cli/front.sh` |
| `neno selftest` | `tests/cli/selftest.sh` |
| `neno runtime build` | `tests/cli/runtime_build.sh` |
| language cases kept apart from the passing tests | `tests/model-gaps/`, `tests/faults/` |
