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
line 12: did you mean `LINE AS THE MODEL READ IT`? Add --yes to accept this reading.   | LINE AS YOU WROTE IT
```

and after `--yes` (or once the reading is in the lock file) the build carries on and prints:

```
line 12: note: read as `LINE AS THE MODEL READ IT`
```

These two messages show the form of the answer (the capitals stand for your line and the model's line). The release model
gave no fixed reading for any line that was tried for this page, so the form is shown with capitals and not with a real line. A wording the model
was not taught, such as `respond "hi"`, is not rewritten: it gets "I could not understand this line", see below. A fixed reading is one you accept on purpose:
`--yes` writes it to the lock file `FILE.neno.lock`, so you are not asked about the same line again
with the same model.

## 2. A question

Here is a real one, from a line that puts two texts in a sentence the language has no form for:

```
reply with "a" and "b"
```

and the build says (the line number is the line in your file):

```
line 4: I am not sure I read this line right (lowest confidence 59%); did you mean a clearer or shorter wording? Check it with `neno build --show`, or add --yes to keep it as read.   | reply with "a" and "b"
```

The exit code is 1 and nothing is built. Every other line of the file was read, and the build
lists all the lines that need your confirmation in one pass. Lines of the examples that the model reads
surely, such as `find the note in notes whose id is the id in the path and owner is the person` in
`examples/notes-ui/notes.neno`, build without a question.

Another, from a line written with a looser wording than the language uses (`reply 200 "hi"` gives the same kind of answer at 84%):

```
line 4: I am not sure I read this line right (lowest confidence 51%); did you mean a clearer or shorter wording? Check it with `neno build --show`, or add --yes to keep it as read.   | respond "hi"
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
line 2: the chunks take 2 strings but the line has 1
```

The source line was `when someone visits /about` (the second line of the file, `serve on port 8080` before it). The model read it as something that
needs two texts, and the line only has one, so the build stopped, and `--yes` does not change that. Writing `when someone GETs /about` works.
The same message with other numbers is what `reply 201 with "hi" with "x"` and `log "a" "b"` give.

```
block 1: chunk 0 `v_num` is not allowed in a top-level unit
block 1: chunk 1 `stop_with` is not allowed in a top-level unit
```

The source line was `listen on port 80` as the first line of a file. The model wrote pieces that only belong inside a block, and the check
refused them. Writing `serve on port 8080` works. A line inside a block can give `1 value(s) are left on the stack at the end of the line`
(for example `log "a" then reply with "b"`) or `unexpected marker token ...`: the same kind of refusal.

```
line 2: the model wrote the text "ri", which is not in your source
```

The source line was `round 2 to 1 decimal as r1` under `when the program starts`. The model wrote a name that is not the one in your line,
and the check noticed that this text is not in your source. (`when someone GET /x` is read as unsure at 86%; with `--yes` it stops with
`the chunks take 2 strings but the line has 1`.)

```
line 3: I am not sure I read this line right (lowest confidence 88%); did you mean a clearer or shorter wording? Check it with `neno build --show`, or add --yes to keep it as read.   | when someone GETs x
```

The source line was `when someone GETs x` (a path must start with `/`). The model's reading of the line was
shaky, so the build stops and shows the line back. Only `--yes` keeps a reading as it is, and for this line `--yes` then stops with
`I could not understand this line (the model read a text, number or path number 1 in it, but the line has only 0)`.

```
line 4: I could not understand this line (output must start with <BIN>, <FIX> or <ASK>); did you mean a different wording?
```

The source line was `reply with "hi".` (a full stop at the end). The model's output was not a piece of code at all.
The same message starts with "the model wrote bytes that are no known chunk" when the output looks like code but is
not made of chunks the shell knows, which is what `respond "hi"` gives once you add `--yes` (without it you are first asked about the shaky reading).

```
line 3: the model left out part of this line (its quoted texts or numbers [3] are not used); did you mean a shorter line, or the same line split in two?
```

This message is for a line where the model dropped part of the line, so that a text or number of your line is not used. The release model
gave a different refusal for every line tried for this page (a line with two sentences in one, `if ... then reply ...`,
gives `the chunks take 1 strings but the line has 2`), so a real line for this message is not shown.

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
neno: no model file found. Looked for: --model, the NENO_MODEL variable, and /Users/you/.neno/models/default.nmw. Download the model file (a .nmw file) from ...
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

## Answers a built program sends

A program built with `neno build` answers a request it cannot use with a plain HTTP status. The
sizes are fixed limits (`docs/settings.md`); only the password length is a setting.

| Status | When |
|---|---|
| 400 | two `Content-Length` headers, a `Content-Length` that is not a number, or a header name with a space or tab before the colon |
| 400 | a JSON body with the same key twice, or a value containing `\u0000`: that field counts as missing for `the body must have` |
| 408 | the request took longer than 30 seconds from its first byte to arrive |
| 413 | the body is over 1,048,576 bytes |
| 414 | the path and query are over 2,046 bytes |
| 431 | the headers are over 16,383 bytes, or there are more than 128 headers |
| 422 | `hash` is given a password longer than `NENO_MAX_PASSWORD` ("the password is too long") |
| 501 | a request body sent in chunks |
