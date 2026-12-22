# Neno 0.2.0

<img src="img/how-it-works.svg" alt="Five steps from English to a program: your English lines, the shell splits the source and names your texts, the model writes the machine code, the shell checks, places and links it, one native program." width="800">

Neno is a language for backend servers that reads like English, compiled straight to a native binary by a model of about half a million parameters. In 0.2.0 the model writes the machine code of every line of your source, and the routines underneath it. There is no C runtime and no C compiler in the build: the server, JSON, storage, login and the linker are Neno programs, built together with yours. The shell reads your source, names your strings, places them and links.

## Install

Linux on arm64 or x86-64. You need `curl` (or `wget`) and `tar`, nothing else.

```
curl -fsSL https://raw.githubusercontent.com/slm4apps/neno/main/install.sh | sh
neno run --time 15 ~/.neno/examples/hello.neno
```

The installer needs no admin rights, downloads the program for your system and the model, and checks the sha256 of both.

## Files

| File | Where | sha256 |
|---|---|---|
| `neno.nmw`, the model (2,018,843 bytes) | [Hugging Face](https://huggingface.co/slm4apps/Neno), tag `v0.2.0` | `40cee7c48a3a9791e91711c0619c61fb712cc3487be1c026251cdb0f6705e2d9` |
| `neno.gguf`, the same model for llama.cpp (2,031,072 bytes) | [Hugging Face](https://huggingface.co/slm4apps/Neno), tag `v0.2.0` | `b9f4eb4c7ea7d8b1d9da83ef00cc511e572e1fe4803481b2a12053fbb6f8d502` |
| `neno-0.2.0-linux-arm64.tar.gz` | GitHub release | `a7f5953f7fb174cb6af282296670526da041a6aa6eaa26d4235b108b0bc27ba0` |
| `neno-0.2.0-linux-x86_64.tar.gz` | GitHub release | `d27672b0d2278d3290018a2ee14b766c27832d50029a079c1c1c965c1cab6d80` |

The checksums of the archives are also in `SHA256SUMS` in the release.

## What is new

### The language

- `repeat while CONDITION`, and `for each X in the LIST` in the body of a handler or phrase. Neno is Turing complete.
- `remember V as NAME`, and tables `kept in memory` (`there is a table T with ..., kept in memory`).
- Your own phrases: `define "NAME" taking A and B`, `give back V`, and `do "NAME" with A and B as R`.
- Exact decimals. Numbers are held as whole numbers of the smallest unit, with `divided by`, `remainder` and `round V to N decimals as NAME`. A calculation can differ from 0.1, which used floating point.
- Comparisons in `find ... whose`: `is less than`, `is more than`, `contains`.
- Plugins written in Neno: `use the NAME plugin`. The default plugins are store, json, crypto, text, bytes, request, reply, rows, login and system; they are Neno source built with your program.
- `neno test` runs your `*.test.neno` files.

### The build

- No C runtime, no C compiler, no SQLite. Data lives in an append-only file per table.
- The assembler (arm64 and x86-64) and the linker are written in Neno.
- Output is a native Linux program: arm64 and x86-64. The x86-64 program is made by writing each operation the model chose in the x86-64 instructions for it.
- Fixed sizes are build-time errors with a plain message.

### The model

- A new model file, the same size as before: 504,704 parameters (64 dimensions, 10 layers, 4 attention heads), a 265-token byte vocabulary, and a context of 16,384 tokens.
- Gate: 1,800 of 1,800 freshly generated held-out blocks were exact, 0 silent. Example and test programs: 26 of 27 built byte for byte like the reference. Method and tables: [`safety.md`](safety.md).
- `neno.gguf`, for llama.cpp: a `llama` architecture file that takes raw token ids. It gives the same tokens as the built-in engine on 28 of 28 test lines, with an f32 KV cache on the CPU.

<img src="img/gate-result.svg" alt="Release gate result: 1,800 held-out blocks, 1,800 exact." width="800">

### Speed

A built program serves about 1,750 requests a second, idles at about 0.7 MB and answers 51 to 101 ms after it starts, measured on a phone. All the numbers: [`benchmarks.md`](benchmarks.md).

<img src="img/speed.svg" alt="Four figures for a built Neno program on one phone: binary 918 KB, idle memory about 0.7 MB, about 1,750 read requests a second, start to first answer 51 to 101 ms." width="800">

## Moving from 0.1

[`compatibility.md`](compatibility.md) lists what stays and what changes, and how to move between the two tracks.

## Next

The Mac and a dedicated x86-64 model come next (0.2.1), then Windows (0.2.2), then apps of every kind on every platform. See [`ROADMAP.md`](../ROADMAP.md).

Plans changed after this release; the current plan is in [`ROADMAP.md`](../ROADMAP.md).
