# Third party notices

Neno itself is under the Apache License 2.0 (see LICENSE), and the C runtime in `runtime/` is under MIT-0 (see
`runtime/LICENSE`). This file lists the third party work that is part of what we ship, with the licence texts.

The Neno shell has no third party Rust crates (`shell/Cargo.toml` has no dependencies). The model file has no third party
text or weights in it. The pet and icon pictures in the examples are small inline SVG drawings written for this project,
and the pages use the system font stacks, so there are no font or icon files to credit.

| Part | Where | Licence |
|---|---|---|
| SQLite | the database library every built program uses | public domain |
| Zig 0.15.2 (C compiler and linker for Linux programs) | downloaded by the installer into `~/.neno/tools/zig`, not part of the bundle | MIT |
| QEMU 7.2 `qemu-aarch64` (starts the arm64 programs on Linux x86-64) | `tools/qemu/` in the Linux x86-64 bundle | GPL version 2 |
| Svelte 5.61.0 (runtime code inside each built page) | `examples/*/public/assets/*.js` | MIT |
| clsx 2.1.1 and esm-env 1.2.2 (small helpers Svelte bundles) | `examples/*/public/assets/*.js` | MIT |
| Tailwind CSS 4.3.5 (generated styles) | `examples/*/public/assets/*.css` | MIT |

Every file under `examples/*/public/assets/` is a build output of `examples/ui` and maps to a row above. The build
tools (Vite, esbuild, the Svelte compiler) are not shipped; the lock file `examples/ui/package-lock.json` names the exact
versions.

## SQLite

SQLite is in the public domain. The authors have dedicated it to the public: "The author disclaims copyright to this
source code. In place of a legal notice, here is a blessing: May you do good and not evil. May you find forgiveness for
yourself and forgive others. May you share freely, never taking more than you give." On macOS, `neno build` links the
SQLite library that comes with the system. On Linux and Windows, and for an Android build, the SQLite source
(`vendor/sqlite3.c`, `--sqlite-c`) is compiled into the program.
See https://www.sqlite.org/copyright.html.

## QEMU (GPL version 2)

The Linux x86-64 bundle contains `tools/qemu/qemu-aarch64`, the unmodified static build from Debian's `qemu-user-static`
package (QEMU 7.2). It is a separate program that `neno run` starts; Neno does not link to it. Its licence text and the
address of its source are in `tools/qemu/COPYRIGHT` and `tools/qemu/SOURCE`. Source: https://sources.debian.org/src/qemu/.

## Zig (MIT)

The installer downloads Zig 0.15.2 from https://ziglang.org/download/ (sha256 checked) into `~/.neno/tools/zig`. `neno build`
uses it as the C compiler and linker for the programs it builds on Linux and Windows. Zig is not part of the bundles.

## Svelte (MIT)

Version 5.61.0. Licence text as shipped in the package:

```text
Copyright (c) 2016-2026 [Svelte Contributors](https://github.com/sveltejs/svelte/graphs/contributors)

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

## Tailwind CSS (MIT)

Version 4.3.5. Licence text as shipped in the package:

```text
MIT License

Copyright (c) Tailwind Labs, Inc.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## clsx (MIT)

Version 2.1.1. Licence text as shipped in the package. The e-mail address that follows the author's name in the
package is left out here.

```text
MIT License

Copyright (c) Luke Edwards (lukeed.com)

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

## esm-env (MIT)

Version 1.2.2. Licence text as shipped in the package:

```text
Copyright 2022 Benjamin McCann

Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the “Software”), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```
