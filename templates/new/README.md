# My Neno app

Run it (stops after 60 seconds, open http://localhost:8080/): `neno run app.neno`
Build a native program named `app` in this folder: `neno build app.neno`
Start `./app` from this folder: it reads the page from `public/` next to it. The data is kept in `store.log` in the folder you start it in (`NENO_DB` names another file).
Edit `app.neno`, then run it again.
The docs and more examples are in the Neno repository: `docs/language-guide.md` and `examples/`.
Keep `app.neno.lock` with your source: it records the readings you accepted.
