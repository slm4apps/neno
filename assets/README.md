# The game in `neno boxy`

The finished programs of `examples/games/boxy.neno`, one for each system. `lint-*` are the finished linter (`neno lint`), made the same way from `examples/lint/lint.neno`. Make them again when the game, the terminal plugin or the linker changes.

They are built by the model:

    neno build examples/games/boxy.neno --target linux-x86 --plugins plugins -o assets/boxy-linux-x86    (also macos-arm64, linux-arm64; the same for examples/lint/lint.neno)

The Neno `neno` (plugins/boxy.neno, plugins/front.neno) starts these files from the assets folder; tests: tests/cli/lint.sh, tests/cli/boxy.py.
