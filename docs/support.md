# Support and updates

What you can expect from a Neno release, and how to move between them.

## Which version gets what

| Release | What it gets |
|---|---|
| The latest release | Every fix: bugs, security, and anything the language or the model needs. |
| The previous minor line (0.2.x while 0.3 is the latest) | Security fixes only, for 3 months after the new minor line comes out. Then it is unsupported. |
| Older lines | Nothing. Your programs keep running (a built program is one static file that does not depend on Neno), and you can keep using the version you have, but no fix will come. |

A fix inside a minor line (0.2.0 to 0.2.1) never changes the language version or the ABI version (see
[compatibility](compatibility.md)). If a fix needs that, it is a new minor line.

## Release notes

Every release lists "Changed from" the previous one in [`CHANGELOG.md`](../CHANGELOG.md): what is different, what was removed and what was
renamed. Nothing is dropped without being listed there. `neno update` prints that part when it installs a release.

## Updating

Nothing updates by itself. You choose:

- `neno update` installs the latest release beside the one you have, checks its sha256 against the release's `SHA256SUMS`, and switches to it.
  It prints what changed.
- `neno update --to X.Y.Z` installs a given version (also an older one).
- `neno versions` lists the installed and the available versions, `neno use X.Y.Z` switches, `neno remove X.Y.Z` deletes one.
- After a successful `neno build`, at most once a day, one line says when a newer release exists. The check itself runs in the background after a build, so the line shows on a later build. It never blocks or fails a build and says
  nothing when you are offline. `NENO_NO_UPDATE_CHECK=1` turns it off.

The old version stays installed until you remove it, so going back is `neno use X.Y.Z`.

## Pinning a version

A project is pinned to the Neno version and the model of its first build: the first line of `app.neno.lock` reads
`neno 0.2.0 model <sha256 of the model file>`. Commit the lock file and everyone builds the same bytes from the same source.

- After an update, `neno build` still builds a pinned project with the pinned version when it is installed, and says so.
- When the pinned version is not installed, the build stops and tells you to run `neno update --to X.Y.Z`, or `neno build --repin` to move the project to the active version.
- `--repin` is the only thing that changes a pin. A build never moves it silently.
- A build with the pinned version but another model file stops too (use the pinned model, or `--repin`).

To keep a team on one version without any pin, install it with `install.sh --version X.Y.Z` (or `NENO_VERSION=X.Y.Z`).

## Integrity

`install.sh` checks the sha256 of the bundle and of the model against values written in the script itself, and for a version other than the
script's own against the `SHA256SUMS` of that release. `neno update` checks both against the release's `SHA256SUMS`. A mismatch installs
nothing. A signature file for each release (minisign), checked on top of the sha256, is planned.

## Reporting a problem

Security problems: see [SECURITY.md](../SECURITY.md). Everything else: an issue on the repository, with the output of `neno --version`.
