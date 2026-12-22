# Neno 0.2.2

Neno 0.2.2 brings fixes to the program, the plugins and the documents. It uses the 0.2.1 model weights.

## Install

```
curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
neno run --time 15 ~/.neno/examples/hello.neno
```

If you have 0.2.1, `neno update` installs 0.2.2 beside it. Neno 0.2.2 is installed in `~/.neno/versions/0.2.2/`.

Neno 0.2.2 has bundles for Linux (arm64 and x86-64) and for a Mac with Apple silicon.

## Files

| File | Where | sha256 |
|---|---|---|
| `neno.nmw`, the model (2,018,843 bytes) | [Hugging Face](https://huggingface.co/slm4apps/Neno) | `40cee7c48a3a9791e91711c0619c61fb712cc3487be1c026251cdb0f6705e2d9` |
| `neno-0.2.2-linux-arm64.tar.gz` (900,470 bytes; `bin/neno` inside is 1,409,296 bytes) | GitHub release | `a55289a69992d6990129b62589f3cb0adc03129d16de0d41397709eb870092eb` |
| `neno-0.2.2-linux-x86_64.tar.gz` (955,030 bytes; `bin/neno` inside is 1,851,664 bytes) | GitHub release | `31c0d9a49773f57fe4d4643a104880c90e44ae09bf4abe0db7f3d0d402ce73d6` |
| `neno-0.2.2-macos-arm64.tar.gz` (914,709 bytes; `bin/neno` inside is 1,462,896 bytes) | GitHub release | `f55ffa3faf28b5cbd018987c822e207b1d8f6a2e76def26bb788da27669eeb2b` |

The model file is byte for byte the one of 0.2.1 and 0.2.0.

## What changed

Changed from 0.2.1:

- Builds reuse cached lines, so a second build of the same source is faster, and the build log says "cached" for the lines that came from the cache.
- `neno build --boxy` and `neno test --boxy` open the game while the command runs; press q to leave.
- `neno build` on a file with only comments stops with exit 2 and `there is nothing to build`. `neno build SOURCE --model FILE`, where FILE is not a Neno model file, stops with exit 2 and `not a Neno model file`. These are the messages in [`errors.md`](errors.md).
- A table-row field used directly as a call argument works.
- `for each X in V` runs zero passes when V is missing (a file that does not exist, a setting that is not set); any other value that is not a list or bytes stops with exit 73.
- Negated text tests the language does not have (`does not start with`, `doesn't contain`, `ends with` and similar) stop the build with a "did you mean".
- `wait N seconds` accepts 0 to 86400 seconds. A value outside that range fails with a message that names the range.
- A range bound held as whole-number text (for example a setting or a field) is used as its number.
- An app folder with its own `plugins/` folder holding only its plugin (as the chess, poll and split examples do) builds without `--plugins`: the core plugins come from the installed Neno. A `--plugins` folder that lacks one of the core plugins stops with exit 2 and names the missing file.
- The sandbox can be turned off in one plain way: `--direct` for one `neno run`, `neno dev` or `neno test`, or `NENO_SANDBOX=off` for every run. `neno` then prints one line saying the sandbox is off, how to turn it back on, and where a server listens (all interfaces unless `NENO_HOST` is set). `neno test --direct` is new.
- Sandbox errors say their cause and the fix ([`safety.md`](safety.md), "Sandbox errors and how to fix them").
- Settings ([`settings.md`](settings.md)): `NENO_MAX_MEMORY` is new and sets the most memory a program may use (for example `64M` or `2G`; not set means no limit of Neno's own). `NENO_UPDATE_CHECK=off` turns off the update line after a build. `NENO_CACHE=off` builds without the line cache. `NENO_TEMPLATES` names the folder of starter files that `neno new` copies. `NENO_ASSETS`, `NENO_BUILD_TOOL`, `NENO_ENGINE` and `NENO_RELEASE_BASE` are for people who work on Neno.
- Lock files: `--repin` also records changed plugin hashes and drops unused plugin pins, `--forget-yes` clears remembered `--yes` readings, and `--no-lock` or `NENO_LOCK=off` turns the lock file off.
- Remove `--lines`, `--cc` and `--sqlite-c` from scripts; no replacement flags are needed. `NENO_NO_UPDATE_CHECK`, `NENO_NO_CACHE` and `NENO_TARGET` are replaced by `NENO_UPDATE_CHECK=off`, `NENO_CACHE=off` and `--target`. Each old name stops with exit 2 and a message.
- `--target linux-x86_64` is the name of the x86-64 Linux target (the old `linux-x86` still works). `neno build` refuses the options of `neno run` (`--time`, `--forever`, `--watch`, `--direct`, `--log`) with a message naming the option; `neno test` refuses `--target`.
- `neno help` lists `update`, `versions`, `use`, `remove`, `version` and `-V`, `--repin` and `-j`, and puts `info` and `selftest` under "for model developers".
- 53 examples build and pass the check assigned to them.
- The SLM4Apps Discord is linked from the README and the contributing guide.

## How to update

Nothing to change in your source or your data. Run `neno update`. Projects keep building with the version in their lock file until you run `neno build FILE --repin` ([`reference.md`](reference.md), "Lock files").

## Model

0.2.2 uses the model weights of 0.2.1, which are those of 0.2.0. Neno 0.2.0 scored 1,800 of 1,800 freshly generated held-out blocks exact, 0 silent, on its gate. Method: [`safety.md`](safety.md).
