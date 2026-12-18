# What the tool tells you when a line is not clear

Neno has no "syntax error, figure it out" message. When the model cannot compile a line with
confidence, the build gives one of three kinds of answer, and says which line it is about:

1. **Fixed.** The model read your line as a slightly different, correct line. It says what it
   read and carries on, once you have agreed.
2. **A question.** The model is unsure, or there is more than one meaning. It shows the line back
   and asks you to say it more clearly, or to confirm.
3. **A compiler bug, or a refusal to build.** The model wrote something the shell's checks do not
   accept. The build stops and says what is wrong. Your line may be fine. Nothing is built, and
   nothing wrong is built.

A fourth thing is not an answer about a line: a problem with the file or the setup, such as a
missing model or a wrong indent. Those stop the command with exit code 2.

The tool never refuses a line without saying why, and it never makes up a meaning silently. Every
example below was produced by running `neno build` with the model this release was checked
against. The line numbers and the exact confidence figures belong to that run and will differ for
your lines. Where a path would appear in a message, it is written as `/Users/you/.neno/models/default.nmw`.

Exit code 1 means "the build stopped and nothing was written": kinds 2 and 3. Exit code 2 means
the command could not run. `docs/reference.md` has the full list.

## 1. Fixed

When the model reads a line as a different correct line, the line it read is shown. Until you
agree, the build stops:

```
line 12: did you mean `reply with "hi"`? Add --yes to accept this reading.   | respond "hi"
```

and after `--yes` (or once the reading is in the lock file) the build carries on and prints:

```
line 12: note: read as `reply with "hi"`
```

These two messages show the form of the answer. A fixed reading is one you accept on purpose:
`--yes` writes it to the lock file `FILE.neno.lock`, so you are not asked about the same line again
with the same model.

## 2. A question

Here is a real one. A file whose third line is written with a looser wording than the language uses:

```
serve on port 8080

whenever a user opens /about
  reply 200
```

and the build says:

```
line 3: I am not sure I read this line right (lowest confidence 71%); did you mean a clearer or shorter wording? Check it with `neno build --show`, or add --yes to keep it as read.   | whenever a user opens /about
```

The exit code is 1 and nothing is built. Every other line of the file was read, and the build
lists all the lines that need your confirmation in one pass.

Another, from the line `show the page /about`:

```
line 3: I am not sure I read this line right (lowest confidence 48%); did you mean a clearer or shorter wording? Check it with `neno build --show`, or add --yes to keep it as read.   | show the page /about
```

What to do:

1. Read the line. Is it what you meant?
2. Look at what it was compiled to: `neno build FILE --show`. It prints each line followed by the
   pieces the model chose, in plain words.
3. Either write the line the way the examples do, or split it into shorter lines. Shorter, plainer
   lines are read with more confidence.
4. If the line is right as it is, say so: `neno build FILE --yes`. The build keeps the reading and
   remembers it in `FILE.neno.lock`. A different model, or an edit to the line, asks again.
5. Test what it does. A confirmed line is still a model's reading of your words. For lines that
   decide who can see or change what, test the behaviour with real requests. `docs/safety.md` says
   why.

`neno build FILE --explain` prints the confidence for every line, not only the unsure ones. It is
only a display.

The model can also ask with a choice. That is shown as `line N: did you mean: ...` and the build
stops with exit 1.

## 3. A compiler bug, or a refusal to build

The shell checks everything the model writes before it uses it: that the pieces fit together, that
the texts and numbers of your line are all used, and that no text appears that is not in your
source. When a check fails, the build stops. Your line may be
fine and the model wrong. That is a compiler bug, and the check has caught it for you.

Examples, each from a real run:

```
line 1: the chunks take 2 strings but the line has 1
```

The source line was `listen on port 80`. The model read it as something that needs two texts, and the
line only has one, so the build stopped. Writing `serve on port 8080` works.

```
line 2: the model wrote the text "GETs", which is not in your source
```

The source line was `when someone GET /x` (the method word is `GETs`). The model filled in
the word it expected, and the check noticed that this word is not in your line.

```
line 2: I could not understand this line (output must start with <BIN>, <FIX> or <ASK>); did you mean a different wording?
```

The source line was `when someone GETs x` (a path must start with `/`). The model's output was not a
piece of code at all.

```
line 3: the model left out part of this line (its quoted texts or numbers [3] are not used); did you mean a shorter line, or the same line split in two?
```

The source line had two sentences in one (`if ... then reply ...`). Part of the line was dropped, and the
check noticed that a text was not used.

What to do:

1. Rewrite the line in the shape the examples use, or split it. Most of these go away with a
   plainer line.
2. If you think the line is correct and is written the way `docs/language-guide.md` shows, it is
   a compiler bug. Please report it (below). The build stopping was the right thing to happen.
3. A line that builds is the model's reading of your words. Test what it does with real requests.

`docs/safety.md` says what we measure for lines that build and do something other than the source
says, and how to report one.

### How to report a compiler bug

Open an issue with:

- the source line, and the lines above it that it depends on (table declarations);
- the output of `neno build FILE --show`;
- the model: the output of `neno info MODEL.nmw` and its sha256 (`shasum -a 256 MODEL.nmw`);
- the output of `neno --version`;
- what you expected the line to do.

A refusal that a plainer wording fixes is still useful to us: it shows which wordings to look at.

## Problems that are not about a line

These stop the command with exit 2 and a message that starts with `neno:`:

```
neno: no model file found. Looked for: --model, the NENO_MODEL variable, and /Users/you/.neno/models/default.nmw. Get the model file ...
```

No model is installed. Install one with `./install.sh --model PATH/TO/MODEL.nmw`, or pass
`--model`. See `docs/reference.md`.

```
neno: line 3: this line is indented by 3 spaces; did you mean 2 or 4? Each level is 2 spaces (or one tab)
```

```
neno: e.neno: there is nothing to build: the file has no sentences (only blank lines and # comments, or nothing at all). A server needs at least `serve on port 8080`; see examples/hello.neno
```

```
neno: junk.nmw: not a Neno model file (it does not start with the Neno model marker)
```

A build also prints notes that are not errors, for example
`note: app.neno has no `serve on port 8080` sentence, so the program will stop when it starts`.
They say what the build noticed, and the build goes on.

### Plugins

These stop the build with exit 2 and a message that starts with `neno:` (0.1.1). `NAME` is the plugin you wrote in `use the NAME plugin`:

```
neno: the NAME plugin was not found: looked for plugins/NAME.neno beside app.neno and in ~/.neno/plugins
```

Put the file next to your program, in a folder called `plugins`, or in `~/.neno/plugins`.

```
neno: the NAME plugin changed: PATH has sha256 HEX but the lock file says HEX
```

The plugin file is not the one the lock file pinned. If the change is yours, remove the line `plugin NAME HEX` from `app.neno.lock` and build again; the new content is pinned.

```
neno: the NAME plugin may only hold define blocks and `when the program starts` blocks; got: ...
neno: the NAME plugin uses another plugin; plugins do not nest in 0.1.1
```

A plugin holds `define` blocks and `when the program starts` blocks only, and no `use` line.

The note `note: app.neno has no `serve on port 8080` sentence, so the program will stop when it starts` is also printed for a program that runs once. It is expected there.

## Answers a program sends when a step fails

A step that cannot run (a byte outside 0 to 255, a path outside `NENO_FILES`, a loop past `NENO_MAX_LOOP`, a phrase that calls itself) prints one line on standard error that starts with `neno:`. In a `when the program starts` block the program then exits with 1. In a request handler the request fails. The lines:

| Message (start) | Cause |
|---|---|
| `neno: put the byte: the byte is not a whole number from 0 to 255` | a byte outside 0 to 255 |
| `neno: put the byte: the position is outside the buffer` | writing past the end of a buffer |
| `neno: make a buffer: the size is not a whole number from 0 to NENO_MAX_BUFFER` | a buffer size that is negative, not whole or over `NENO_MAX_BUFFER` |
| `neno: a loop ran past NENO_MAX_LOOP passes`, `neno: a loop would run past NENO_MAX_LOOP passes` | a `for each` with more passes than `NENO_MAX_LOOP` |
| `neno: do: a phrase cannot run itself (recursion is not in 0.1)` | a phrase that calls itself, or calls too deep (64 levels) |
| `neno: do: there is no phrase with that name (define it before it is used)` | `do "NAME"` with no `define "NAME"` |
| `neno: write the file: it could not be written`, `neno: write the first N bytes: N is more than the length` | the file sentences |

A path that starts with `/` or has a `..` part is refused: `neno: write the file: the path must be inside the files folder (no leading / and no ..)`, or `neno: read the bytes: ...` with the same words. Reading a file that is missing or too big gives none.

## Answers a built program sends

A program built with `neno build` answers a request it cannot use with a plain HTTP status. The
sizes are settings (`docs/settings.md`).

| Status | When |
|---|---|
| 400 | two `Content-Length` headers, a `Content-Length` that is not a number, or a header name with a space or tab before the colon |
| 400 | a JSON body with the same key twice, or a value containing `\u0000`: that field counts as missing for `the body must have` |
| 408 | the request took longer than `NENO_REQUEST_SECS` to read |
| 413 | the body is over `NENO_MAX_BODY` |
| 414 | the path and query are over `NENO_MAX_URL` |
| 431 | the headers are over `NENO_MAX_HEADER_BYTES` or `NENO_MAX_HEADERS` |
| 422 | `hash` is given a password longer than `NENO_MAX_PASSWORD` ("the password is too long") |
| 501 | a request body sent in chunks |
