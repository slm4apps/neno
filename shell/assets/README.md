# The game in `neno boxy`

The finished programs of `examples/games02/boxy.neno`, one for each system. Make them again when the game, the terminal plugin or the linker changes:

    python3 tools/native/machwrite.py examples/games02/boxy.neno shell/assets/boxy-macos-arm64     (on a Mac)
    python3 tools/native/elfwrite.py linux-arm64 examples/games02/boxy.neno shell/assets/boxy-linux-arm64
    python3 tools/native/elfwrite.py linux-x86 examples/games02/boxy.neno shell/assets/boxy-linux-x86

`lint-*` are the finished linter (`neno lint`), made the same way from `examples/lint02/lint.neno`.
