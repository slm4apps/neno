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
| `conduit-ui/` | blog: articles, slugs, comments, favourites, follows, feed, pages. It uses `allow requests from "*"` so any web page may call it; in a real program name your own origin |

Folders with `-ui` hold one `.neno` file and a `public/` folder (plain HTML, CSS, JavaScript) that the app serves itself
with `serve the files in "public"`. Run one (it stops after the time you give; `neno run` alone stops after 60 seconds):

    neno run --time 600 examples/shortener-ui/shortener.neno

then open `http://localhost:8080/`. In the sandbox the data is kept in memory only. To keep it in a file, run the
program without the sandbox, on this machine only:

    NENO_BIND=127.0.0.1 NENO_DB=shortener.db NENO_DB_JOURNAL=wal NENO_DB_SYNC=normal neno run --direct --time 600 examples/shortener-ui/shortener.neno

The two `NENO_DB_` settings are the fast database settings, used here so the examples feel quick. Neno's own
default is SQLite's strict setting. When to use which is in `docs/production.md`.

Run one example at a time: every example listens on port 8080 except `validation.neno` (port 3000).
`neno build FILE` writes the program into the folder you are in, named after the source file.
