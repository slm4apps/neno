# Neno examples

| File or folder | What it is |
|---|---|
| `hello.neno`, `static-routes.neno` | smallest servers |
| `validation.neno`, `auth.neno` | request checks, a login |
| `crud.neno` | a table with create, read, update, delete |
| `kept-in-memory.neno` | tables kept in memory only (`, kept in memory`): the rows are gone when the program stops |
| `todo-ui/` | the todo list with a web page |
| `shortener-ui/` | URL shortener: random code, redirect, hit counter |
| `petstore-ui/` | pets with a status filter, orders that check the pet |
| `notes-ui/` | accounts, signed tokens, each person sees only their notes |
| `games/` | games: Boxy (run through a data centre and jump over what is in the way, in the terminal), the Game of Life (a glider walks across a wrapping board in the terminal; `q` quits, `r` starts again), tic-tac-toe (port 8141) and hangman (port 8142) over HTTP, a maze. Life and Boxy use the terminal plugin: build with `--plugins plugins` from the folder of this repository |
| `tools/` | `sum-bytes.neno` (reads a file, writes its sum) and `translate-x86.neno` |
| `conduit-ui/` | blog: articles, slugs, comments, favourites, follows, feed, pages. It uses `allow requests from "*"` so any web page may call it; in a real program name your own origin |
| `chess/` | chess against an engine written entirely in Neno (`plugins/chess.neno`): legal moves with castling, en passant and promotion, alpha beta search, material and piece-square evaluation. `POST /api/move` plays your move and answers with the engine's reply; the page only draws the board. Port 8150. Tests: `neno test examples/chess/chess.test.neno --plugins plugins` (perft counts checked against python-chess) |
| `split/` | bill splitter: a total, a tip percent and the people (optional shares); the sums are done in whole cents by `plugins/split.neno`, so the parts always add up to the total (the cents left over go one each to the people in order). Saved splits are listed and shared by a code. Port 8160. Tests: `neno test examples/split/split.test.neno --plugins plugins` |
| `poll/` | live voting: 2 to 6 options, a link to share, one vote for each browser (a token), results that the page reads every 2 seconds, and a close button for the person who made the poll. Port 8170. Tests: `neno test examples/poll/poll.test.neno --plugins plugins` |
| `shop/` | a larger project in areas: products and orders, three own plugins (`money`, `pricing` that uses `money`, `checks`) in `plugins/`, one test file for each plugin, a curl route check (`smoke.sh`) and a README with the tree and the layout rules. Port 8180. Tests: `neno test examples/shop --plugins plugins` |

Folders with `-ui` hold one `.neno` file and a `public/` folder (plain HTML, CSS, JavaScript) that the app serves itself
with `serve the files in "public"`. Run one (it stops after the time you give; `neno run` alone stops after 60 seconds):

    neno run --time 600 examples/shortener-ui/shortener.neno

then open `http://localhost:8080/`. The data goes to the file `store.log` in the folder the program starts in. To
choose the file and to listen on this machine only, run the program without the sandbox:

    NENO_HOST=127.0.0.1 NENO_DB=shortener.db neno run --direct --time 600 examples/shortener-ui/shortener.neno

The settings of a built program are in `docs/settings.md`; when to use which is in `docs/production.md`.

Run one example at a time: every example listens on port 8080 except `validation.neno` (port 3000).
`neno build FILE` writes the program into the folder you are in, named after the source file.
