# Putting a Neno program on the internet

**A built Neno program listens on all network interfaces by default.** Anyone who can reach the
machine can reach the program. Set `NENO_HOST` before you run it anywhere that matters:

```
NENO_HOST=127.0.0.1 ./app
```

`NENO_HOST` takes an IPv4 address. `127.0.0.1` keeps the program to this machine, which is what you
want when a proxy on the same machine talks to it.

This page is a checklist for the day you deploy. Read `docs/safety.md` and `docs/settings.md` too.

Contents: [before you start](#before-you-start), [the secret](#the-secret), [TLS](#tls-through-a-proxy),
[limits](#limits), [the data file](#the-data-file), [backups](#backups),
[running as a service](#running-as-a-service), [a last check](#a-last-check).

## Before you start

- The sandbox is for `neno run`. For a deployed program, run it as its own user that has no other
  files to lose, and in a folder it may write to and nothing else.
- `neno build` makes programs for Linux on arm64 and on x86-64. Those are the places to deploy to
  (`docs/faq.md`). The program is one file and needs no library, so it also runs in an empty container
  (`docs/docker.md`).
- Test the program the way a visitor would, including the requests that should be refused
  (`docs/safety.md`).

## The secret

Tokens (login) are signed with `NENO_SECRET`.

```
export NENO_SECRET=$(openssl rand -hex 32)
```

- **Always set it** for a real deployment. If it is not set, the program makes a random key for each
  run. Everyone is logged out each time it restarts.
- **Length.** The program uses the first 64 bytes of it. `openssl rand -hex 32` gives 64 characters.
- Keep it out of your source, your shell history and any file others can read. Put it in a file only
  the service user can read, and load it from there.
- Changing it logs everyone out, which revokes every token. Tokens last `NENO_TOKEN_DAYS` days
  (30 by default). Lower that if 30 days is too long.

## TLS through a proxy

The program speaks plain HTTP. Put a reverse proxy in front that does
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

## Limits

Every program has the same fixed limits (`docs/settings.md`):

| What | Limit | Answer |
|---|---|---|
| Request body | 1,048,576 bytes | 413 |
| Request line and headers | 16,383 bytes, 128 headers | 431 |
| Path and query | 2,046 bytes | 414 |
| A request that does not arrive in time | 30 seconds from its first byte | 408 |

Because the program serves one connection at a time, the 30 seconds is how long one slow client can hold
everyone else up. Keep a proxy in front.

## The data file

Storage is an append-only file, written by a plugin written in Neno. The file is `NENO_DB`. If it is
not set the file is `store.log` in the folder the program starts in.

```
NENO_DB=data/app.log
```

- Give a name relative to the folder the program starts in, and start the program from a folder it may write
  to. An absolute path is refused.
- If the file cannot be opened the program says so on standard error and stops.
- The program keeps the rows in memory, and each add, change and delete is written at the end of the file and
  forced to disk before the reply is sent. A power cut can leave a half written last record. The program
  drops it when it starts again.
- A table written `, kept in memory` is not in the file and is gone when the program stops.

Whatever you choose, test a restart (stop the program, start it again, read your data back) before
you rely on it.

## Backups

The data is one file. Copy it from a schedule, copy the result somewhere else, and restore a backup
once to see that it works. A copy taken while the program writes can end in a half written record, which
the program drops when it starts from that copy. Back up also:

- the source `.neno` file and its `.lock` file (the readings you accepted),
- the secret, kept somewhere safe and separate (without it, tokens made before are invalid, but
  nothing else is lost).

Passwords are stored as hashes, so a backup holds hashes and not the passwords. Treat a backup as
sensitive all the same.

## Running as a service

Run the program under whatever starts programs on your machine, restarts it if it stops, and
captures its output. On Linux that is usually `systemd`. This unit file is a starting point
(`/etc/systemd/system/myapp.service`); fill in your own paths:

```
[Unit]
Description=myapp
After=network.target

[Service]
User=myapp
WorkingDirectory=/usr/local/myapp
ExecStart=/usr/local/myapp/myapp
Environment=NENO_HOST=127.0.0.1
Environment=NENO_DB=data/app.log
EnvironmentFile=/usr/local/myapp/secret.env
Restart=always

[Install]
WantedBy=multi-user.target
```

`secret.env` holds one line, `NENO_SECRET=...`, and is readable by the service user only.

Notes:

- `Restart=always` restarts the program if it stops. Watch the log after a change, so that a
  program that stops at once does not restart in a loop unseen.
- A port below 1024 can need special rights, depending on the system. Let the program use a high port such as 8080 and let the
  proxy listen on 443.
- To update: build the new version with `neno build`, copy it over the old one, restart the service.
  Back up the data file first.

On an Android phone, the program runs from Termux or `adb`, with the same settings as environment
variables, and the same advice about the address and the secret applies.

## A last check

Before you tell anyone the address:

1. `NENO_HOST` is set to what you intend, and a port scan from outside sees only the proxy.
2. `NENO_SECRET` is set, a long random value, and not in the repository.
3. The proxy does TLS, and plain HTTP redirects to it.
4. `NENO_DB` is a relative name in a folder on a local disk that the program may write to, and the program started.
5. A backup has been taken and restored once.
6. The requests that must be refused (no token, someone else's data, a missing field) were
   tried against the deployed program, and were refused.
