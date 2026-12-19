# The game in `neno boxy`

The finished programs of `examples/games/boxy.neno`, one for each system. Make them again when the game, the terminal plugin or the linker changes:

    python3 tools/native/machwrite.py examples/games/boxy.neno assets/boxy-macos-arm64     (on a Mac)
    python3 tools/native/elfwrite.py linux-arm64 examples/games/boxy.neno assets/boxy-linux-arm64
    python3 tools/native/elfwrite.py linux-x86 examples/games/boxy.neno assets/boxy-linux-x86

`lint-*` are the finished linter (`neno lint`), made the same way from `examples/lint/lint.neno`.

19 Dec 2026 (plan item X1): `boxy-*` and `lint-*` here are built by the model, not by the Python writers:

    neno build examples/games/boxy.neno --target linux-x86 --plugins plugins -o assets/boxy-linux-x86    (also macos-arm64, linux-arm64; the same for examples/lint/lint.neno)

The Neno `neno` (plugins/boxy.neno, plugins/front.neno) starts these files from the assets folder; tests: tests/cli/lint.sh, tests/cli/boxy.py.
