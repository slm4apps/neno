# Notes for coding agents

This project, or a project that uses it, has `.neno` files. Neno is an English-like language for
backend servers. This is Neno 0.1, the model + runtime edition. A small language model is the
compiler: it writes, for each line, the short piece of machine code that calls Neno's runtime (HTTP,
JSON, database, passwords, settings: C, the same in every program). The `neno` tool reads
your file one line at a time, checks what the model wrote, and links it with the runtime into one
native executable that serves HTTP. Building needs a C compiler.
A short version of this
page, for pasting into other projects, is `llms.txt`.

## Do

- Build: `neno build FILE.neno`. Run for a short time: `neno run --time 15 FILE.neno`.
- Always give `--time`. Do not use `--forever`, `neno dev` or `--watch` in an agent session or a
  background job: they never stop on their own.
- A built program listens on all network interfaces. Start it with `NENO_BIND=127.0.0.1 ./app`, and
  stop it when you are done.
- Read the exit code of `neno build`: 0 built; 1 nothing was built because a line needs an answer or a
  check refused a line; 2 the command could not run (read the `neno:` message).
- Write lines the way `examples/` does, one sentence per line, two spaces per indent level. Copy
  the shape of a sentence from an example. Do not invent new shapes.
- After a build, test with real requests. Test the requests that must be refused (no token,
  someone else's data, a missing field) as well as the ones that should work. A build with no message is
  the model's reading of your lines, and the test shows what it does.

## Do not

- Do not add `--yes` to get past a question. It accepts a reading the model was unsure of. Show the
  person the line and the `--show` output, and let them decide. `--yes` writes the accepted line
  to `FILE.neno.lock`.
- Do not edit `FILE.neno.lock` by hand.
- Write only the sentences in `docs/language-guide.md` and `examples/`. See `docs/faq.md` for what a
  built program does.
- Do not run a built program on a public address without reading `docs/production.md`.
- When you describe how accurate the compiler is, quote the measured numbers in `docs/safety.md`.

## When the build says something

| The message starts like this | Meaning | What to do |
|---|---|---|
| `line N: I am not sure I read this line right` | the model was unsure (exit 1) | rewrite the line closer to an example, or split it; check `neno build FILE --show` |
| `line N: did you mean ...` | a reading needs confirming (exit 1) | show it to the person; do not accept silently |
| `line N: the chunks take ...`, `the model wrote the text ...`, `I could not understand this line`, `the model left out part of this line` | a check refused the model's output (exit 1) | reword or split the line; if the line is plain and right, it is a compiler bug: report it with the line and the `--show` output |
| `neno: ...` (exit 2) | setup problem: no model file, wrong indent, bad option | read the message; it says what to do |

`docs/errors.md` has a real example of each.

## The grammar rules that matter

- Method words are exact: `GETs`, `POSTs`, `PUTs`, `PATCHes`, `DELETEs`. Texts are in double
  quotes, numbers are digits, paths start with `/` and `:name` is a parameter.
- A block is a top level sentence and the lines indented under it. A block that replies ends the request.
- A one line `if` has a comma: `if the name in the query is missing, reply 400 with "who are you?"`.
  An `if` with indented lines under it has no comma, and may be followed by `otherwise`.
- The shape of a small server:

```
serve on port 8080

there is a table users with name and email

when someone POSTs /users
  the body must have a name and an email
  add it to users
  reply 201 with the new user as JSON
```

## Where things are

| What | Where |
|---|---|
| Tour of the language, with examples | `docs/language-guide.md` |
| Commands, options, exit codes, files, settings | `docs/reference.md` |
| The three kinds of answer | `docs/errors.md` |
| Every setting and its default | `docs/settings.md` |
| Safety, the measured numbers, how to report a miscompile | `docs/safety.md` |
| Deploying | `docs/production.md` |
| Questions | `docs/faq.md` |
| Small programs to copy from | `examples/` |
| The grammar, as a file | `lang/grammar` |
