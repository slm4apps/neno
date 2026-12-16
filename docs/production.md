# Putting a Neno program on the internet

**A built Neno program listens on all network interfaces by default.** Anyone who can reach the
machine can reach the program. Set `NENO_BIND` before you run it anywhere that matters:

```
NENO_BIND=127.0.0.1 ./app
```

`NENO_BIND` takes an IPv4 address. `127.0.0.1` keeps the program to this machine, which is what you
want when a proxy on the same machine talks to it. A value that is not an IPv4 address is reported on
standard error and the default (all interfaces) is used, so check the start up lines.

This page is a checklist for the day you deploy. Read `docs/safety.md` and `docs/settings.md` too.

Contents: [before you start](#before-you-start), [the secret](#the-secret), [TLS](#tls-through-a-proxy),
[time and size settings](#time-and-size-settings), [the database](#the-database),
[durability settings](#durability-settings), [backups](#backups),
[running as a service](#running-as-a-service), [a last check](#a-last-check).

## Before you start

- The sandbox is for `neno run`. For a deployed program, run it as its own user that has no other
  files to lose, and in a folder it may write to and nothing else.
- `neno build` makes programs for macOS on Apple silicon and for Android arm64. Those are the places
  to deploy to (`docs/faq.md`).
- Test the program the way a visitor would, including the requests that should be refused
  (`docs/safety.md`).

## The secret

Tokens (login) are signed with `NENO_SECRET`.

```
export NENO_SECRET=$(openssl rand -hex 32)
```

- **Always set it** for a real deployment. If it is not set, the program makes a random key for each
  run and says so on standard error. Everyone is logged out each time it restarts.
- **Minimum length.** It must be at least `NENO_MIN_SECRET` bytes, 16 by default. A shorter one stops
  the program at start with exit code 77 and a message. `openssl rand -hex 32` gives 64 characters,
  which is also the number of bytes the program uses (`NENO_MAX_SECRET`, default 64: any more is ignored,
  and the program says so).
- Keep it out of your source, your shell history and any file others can read. Put it in a file only
  the service user can read, and load it from there.
- Changing it logs everyone out, which revokes every token. Tokens last `NENO_TOKEN_DAYS` days
  (30 by default). Lower that if 30 days is too long.

## TLS through a proxy

The program speaks plain HTTP and closes the connection after each reply. Put a reverse proxy in front that does
TLS, and have the program listen on `127.0.0.1` only.

A Caddy file is enough, and gets a certificate for you:

```
example.com {
    reverse_proxy 127.0.0.1:8080
}
```

With nginx the important lines are the same:

```
server {
    listen 443 ssl;
    server_name example.com;
    # certificate lines go here
    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
    }
}
```

Two things to check in your own proxy:

- The program answers 501 to a request body sent in chunks. Make sure the proxy forwards a
  `Content-Length`. nginx buffers request bodies and does this by default.
- The program serves one connection at a time. A proxy that reads the whole request from a slow client
  before passing it on protects it from slow clients. Most proxies do.

To record a visitor's address, log it at the proxy.

## Time and size settings

All are environment variables, read once at start (`docs/settings.md` has the whole table).

| Setting | Default | What it protects |
|---|---|---|
| `NENO_REQUEST_SECS` | 60 | The total time to read one request, and the same again to write its reply. A request that takes longer gets 408. This is the **request deadline**. |
| `NENO_TIMEOUT_SECS` | 5 | How long one socket read or write may sit idle. It restarts on every byte, so alone it does not stop a client that sends one byte every few seconds. `NENO_REQUEST_SECS` does. |
| `NENO_MAX_BODY` | 1048576 | Bytes in a request body. A larger one gets 413. |
| `NENO_MAX_HEADER_BYTES`, `NENO_MAX_HEADERS` | 16384, 128 | Size and number of request headers. Over: 431. |
| `NENO_MAX_URL` | 2048 | Path and query bytes. Over: 414. |
| `NENO_MAX_ROWS` | no cap | Rows one `find all` returns. Set it if a table can grow large. |

Because the program handles one connection at a time, `NENO_REQUEST_SECS` is how long one slow
client can hold everyone else up. 60 seconds is generous. Many programs are better with 10 or 15:

```
NENO_BIND=127.0.0.1 NENO_REQUEST_SECS=10 NENO_MAX_BODY=65536 ./app
```

Set `NENO_MAX_BODY` to a little more than the biggest legitimate body.

## The database

Storage is SQLite. The file is `NENO_DB`. If it is not set the file is `neno.db` in the folder the
program starts in. Set it to an absolute path in a folder the service user owns:

```
NENO_DB=/usr/local/myapp/data/app.db
```

If the program cannot write the file it says so on standard error and keeps the data in memory only,
and the data is gone when it stops. Look at the first lines of the log after you deploy.

SQLite wipes freed pages (`secure_delete`), so deleted values do not linger in the file.

## Durability settings

Two settings say how hard a commit is forced onto the disk. With neither set, SQLite's own defaults
are used: the safest and the slowest. The examples, the tests and the benchmarks in this project set the fast
settings (`wal` and `normal`) and say so; your program keeps the safe default until you choose.

| Setting | Values | Default when unset |
|---|---|---|
| `NENO_DB_JOURNAL` | `delete`, `truncate`, `persist`, `memory`, `wal`, `off` | SQLite's default, `delete` |
| `NENO_DB_SYNC` | `full`, `normal`, `off` | SQLite's default, `full` |

A value that is not on the list is reported on standard error and ignored.

- `NENO_DB_JOURNAL=wal` and `NENO_DB_SYNC=normal` together are the usual choice for a program
  that writes often.
  - A commit is much cheaper, readers do not block the writer, and the file stays consistent.
  - After a power loss or an operating system crash the last few commits (the ones not yet forced to
    disk) may be missing. A crash of only the Neno program loses none.
  - WAL mode keeps two more files next to the database, `NAME-wal` and `NAME-shm`. They belong to it,
    so move, copy and back up with that in mind (see below).
  - Keep the database folder on a local disk, not a network share.
- `NENO_DB_SYNC=normal` without WAL, and `off`, trade some safety for speed. `NENO_DB_JOURNAL=memory`
  and `off` are for data you can recreate.
- Leave both unset if you write rarely and cannot lose a commit: the defaults are the strictest.

Whatever you choose, test a restart (stop the program, start it again, read your data back) before
you rely on it.

## Backups

The data is one SQLite file (plus the `-wal` and `-shm` files when you use WAL). Do not copy a file
that a running program is writing to with `cp`: you can copy it half way through a commit. Use
SQLite's own backup instead, which is safe while the program runs:

```
sqlite3 /usr/local/myapp/data/app.db ".backup '/backups/app-2026-12-15.db'"
```

Run it from a schedule, copy the result somewhere else, and restore a backup once to see that
it works. The `sqlite3` tool comes with macOS. Back up also:

- the source `.neno` file and its `.lock` file (the readings you accepted),
- the secret, kept somewhere safe and separate (without it, tokens made before are invalid, but
  nothing else is lost).

Passwords are stored as hashes, so a backup holds hashes and not the passwords. Treat a backup as
sensitive all the same.

## Running as a service

Run the program under whatever starts programs on your machine, restarts it if it stops, and
captures its output. On macOS that is `launchd`. This file (`~/Library/LaunchAgents/com.example.myapp.plist`
for one user, or `/Library/LaunchDaemons/` for a machine wide service) is checked as valid, and you
fill in your own paths:

```
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.example.myapp</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/local/myapp/myapp</string>
    <string>--log</string>
  </array>
  <key>WorkingDirectory</key>
  <string>/usr/local/myapp</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>NENO_BIND</key>
    <string>127.0.0.1</string>
    <key>NENO_DB</key>
    <string>/usr/local/myapp/data/app.db</string>
    <key>NENO_DB_JOURNAL</key>
    <string>wal</string>
    <key>NENO_DB_SYNC</key>
    <string>normal</string>
    <key>NENO_SECRET</key>
    <string>REPLACE-WITH-64-HEX-CHARACTERS</string>
  </dict>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>/usr/local/myapp/log/out.log</string>
  <key>StandardErrorPath</key>
  <string>/usr/local/myapp/log/err.log</string>
</dict>
</plist>
```

Notes:

- `--log` (the only option a built program has) writes one line per request on standard output:
  method, path, status, the route that matched and the time in microseconds.
- The secret is in this file, so make the file readable by you only.
- `KeepAlive` restarts the program if it stops, including when it exits with code 77 because of a
  short secret or 71 because the port is in use. Watch the error log after a change, so that a
  program that stops at once does not restart in a loop unseen.
- A port below 1024 can need special rights, depending on the system. Let the program use a high port such as 8080 and let the
  proxy listen on 443.
- The program does not catch the termination signal: it stops at once. SQLite commits are atomic, so a
  commit is either made or not.
- To update: build the new version with `neno build`, copy it over the old one, restart the service.
  Back up the database first.

On an Android phone, the program runs from Termux or `adb`, with the same settings as environment
variables, and the same advice about the address and the secret applies.

## A last check

Before you tell anyone the address:

1. `NENO_BIND` is set to what you intend, and a port scan from outside sees only the proxy.
2. `NENO_SECRET` is set, at least 16 bytes, and not in the repository.
3. The proxy does TLS, and plain HTTP redirects to it.
4. `NENO_DB` is an absolute path on a local disk, and the first lines of the log show no
   "kept in memory only" message.
5. `NENO_REQUEST_SECS` and `NENO_MAX_BODY` fit your program.
6. A backup has been taken and restored once.
7. The requests that must be refused (no token, someone else's data, a missing field) were
   tried against the deployed program, and were refused.
