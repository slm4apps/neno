# Neno examples

| File or folder | What it is |
|---|---|
| `hello.neno`, `static-routes.neno` | smallest servers |
| `validation.neno`, `auth.neno` | request checks, a login |
| `crud.neno` | a table with create, read, update, delete |
| `todo-ui/` | the todo list with a web page |
| `shortener-ui/` | URL shortener: random code, redirect, hit counter |
| `petstore-ui/` | pets with a status filter, orders that check the pet |
| `notes-ui/` | accounts, signed tokens, each person sees only their notes |
| `games/life.neno` | Conway's Game of Life; a program that runs once and prints 12 lines before and after |
| `games/tictactoe.neno`, `games/hangman.neno` | two games played over HTTP (ports 8141 and 8142) |
| `tools/sum-bytes.neno` | a program that runs once: reads a file, adds its bytes, writes the total |
| `tools/translate-x86.neno` | a tool: arm64 machine code to x86-64, checked on two test units |
| `conduit-ui/` | blog: articles, slugs, comments, favourites, follows, feed, pages. It uses `allow requests from "*"` so any web page may call it; in a real program name your own origin |

Folders with `-ui` hold one `.neno` file and a `public/` folder (plain HTML, CSS, JavaScript) that the app serves itself
with `serve the files in "public"`. Run one (it stops after the time you give; `neno run` alone stops after 60 seconds):

    neno run --time 600 examples/shortener-ui/shortener.neno

then open `http://localhost:8080/`. In the sandbox the data is kept in memory only. To keep it in a file, run the
program without the sandbox, on this machine only:

    NENO_BIND=127.0.0.1 NENO_DB=shortener.db NENO_DB_JOURNAL=wal NENO_DB_SYNC=normal neno run --direct --time 600 examples/shortener-ui/shortener.neno

The two `NENO_DB_` settings are the fast database settings, used here so the examples feel quick. Neno's own
default is SQLite's strict setting. When to use which is in `docs/production.md`.

The programs in `games/` and `tools/` use the sentences added in 0.1.1 (values, loops, bytes, files, `define`). The two games
that serve HTTP run like any server above (`neno run --time 600 examples/games/hangman.neno`). A program that runs once
(`life`, `sum-bytes`, `translate-x86`) is built, then started by hand; what follows `--` is for `the argument N`, and
files are read and written in the folder `NENO_FILES` names (the folder you start it in by default):

    neno build examples/games/life.neno
    ./life -- 5

    neno build examples/tools/sum-bytes.neno
    ./sum-bytes

`sum-bytes` reads `input.bin` and writes `sum.txt`, both in the folder you start it in. `translate-x86` is started as
`./translate-x86 -- in.arm out.x86`.

Run one server example at a time: every example listens on port 8080 except `validation.neno` (port 3000), `tictactoe.neno` (8141) and `hangman.neno` (8142).
`neno build FILE` writes the program into the folder you are in, named after the source file.
