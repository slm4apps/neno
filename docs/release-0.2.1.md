# Neno 0.2.1

<img src="img/how-it-works.svg" alt="Five steps from English to a program: your English lines, the shell splits the source and names your texts, the model writes the machine code, the shell checks, places and links it, one native program." width="800">

Neno is a language for backend servers that reads like English, compiled straight to a native binary by a model of about half a million parameters. The model writes the machine code of every line of your source, and the routines underneath it. There is no C runtime and no C compiler in the build.

## Install

A Mac with Apple silicon, Linux on arm64 or Linux on x86-64. On Windows, use WSL (Ubuntu). You need `curl` (or `wget`) and `tar`, nothing else.

```
curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
neno run --time 15 ~/.neno/examples/hello.neno
```

The installer needs no admin rights, downloads the program for your system and the model, and checks the sha256 of both. Neno 0.2.1 is installed in `~/.neno/versions/0.2.1/`. If you have 0.2.0, `neno update` installs 0.2.1 beside it.

## Files

| File | Where | sha256 |
|---|---|---|
| `neno.nmw`, the model (2,018,843 bytes) | [Hugging Face](https://huggingface.co/slm4apps/Neno), tag `v0.2.1` | `40cee7c48a3a9791e91711c0619c61fb712cc3487be1c026251cdb0f6705e2d9` |
| `neno-0.2.1-linux-arm64.tar.gz` (846,748 bytes; `bin/neno` inside is 1,261,840 bytes) | GitHub release | `180bdd11a587787015bb0b65ebdfeebfc580427a195df0185ec9e246f04d75c1` |
| `neno-0.2.1-linux-x86_64.tar.gz` (896,898 bytes; `bin/neno` inside is 1,655,056 bytes) | GitHub release | `66dd2ed7fed25e66ad2f9c743bca9f517f7e2517c041778ac852e3055147b451` |
| `neno-0.2.1-macos-arm64.tar.gz` (858,283 bytes; `bin/neno` inside is 1,315,152 bytes) | GitHub release | `4e0c16ddd9f18d3de49ab274acc05075fd9b5e82b249142fbf46949f16b5c323` |

The model file is byte for byte the one of 0.2.0. The checksums of the archives and of the model are also in `SHA256SUMS` in the release.

## What is new

### Updates and versions

- Versions sit side by side in `~/.neno/versions/X.Y.Z/`, and `~/.neno/bin/neno` links to the active one, so an update never takes away the version you have.
- `neno update` installs the latest release and prints what changed; `neno update --to X.Y.Z` installs a given one. `neno versions` lists installed and available versions, `neno use X.Y.Z` switches, `neno remove X.Y.Z` deletes one. Every download is checked against the release's `SHA256SUMS`.
- `install.sh --version X.Y.Z` (or `NENO_VERSION`) installs a given release.
- After a build, at most once a day, one line says when a newer release exists. `NENO_NO_UPDATE_CHECK=1` turns it off.
- A project is pinned to the version and model of its first build (the first line of `FILE.neno.lock`). A build with another active version uses the pinned one when it is installed, and `neno build --repin` moves the pin on purpose.
- What is supported and for how long: [`support.md`](support.md).

### Fixes

- A silent wrong result is fixed: a top level name in your program (`total`, `out`, `shown`) that was also the name of a local inside a phrase of the built-in routines shared its slot, and a program could print 17 where 5 was right. The names of your program and of the built-in routines are now kept apart, and `tests/runtime_names.test.neno` covers it.
- `neno lint` asks "did you mean" about a bare decimal and changes nothing.
- The documents were checked against the release model, and the wrong notes, the negative-number example, the error examples and the status table were corrected.
- The folders and files lost the `02` in their names, and the 0.1 C runtime is no longer shipped.

## Tests

Measured on the release files:

| Check | Result |
|---|---|
| `neno test` over the `.test.neno` files | 361 checks pass and 1 intended fault is reported |
| CLI and HTTP scripts | 288 checks ok |
| `tests/cli/updates.sh` (versions, update, pin, notice) | 100 of 100 |
| `tests/cli/updates_from_docs.sh` (the same from the documents) | 41 ok |

The model is unchanged, so its gate result stays the one of 0.2.0: 1,800 of 1,800 freshly generated held-out blocks exact, 0 silent. Method and tables: [`safety.md`](safety.md).

<img src="img/gate-result.svg" alt="Release gate result: 1,800 held-out blocks, 1,800 exact." width="800">

## Moving from 0.2.0

Nothing to change in your source or your data. Run `neno update`; your projects keep building with the version in their lock file until you run `neno build --repin`. [`compatibility.md`](compatibility.md) lists what stays and what changes between tracks.
