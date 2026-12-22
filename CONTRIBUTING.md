# Contributing

Thank you for helping. Small pull requests, passing tests and honest numbers are the whole recipe.

## Ways to help without writing code

Ask questions, share what you're building, or discuss ideas in the [SLM4Apps Discord](https://discord.gg/7276hzrYS). Use the GitHub issue forms below for reports that need tracking.

- **Send a source line that built the wrong thing.** Use the "Miscompile" form. A real line from a real program teaches
  us more than our own test list does.
- **Send a line that Neno refused or asked about when it should not have.** Use the "Bug" form.
- **Tell us what words you tried to write.** The "Feature" form is for the language and the tool.

## Build and test

You need a `neno` program built by Neno (install a release with the one-line command, or build one with `tools/release/build.neno`) and its
model. There is no Rust: Neno is written in Neno.

```
NENO=~/.neno/bin/neno make test
```

`make test` at the top of the repository runs `neno test` over `tests/` and `plugins/` (see `tests/run.sh`; `MODEL` names the model file,
`NENO_RELEASE_DIR` the folder of `tools/release/build.neno` when `NENO` is not set). Run it before you open a pull request. The sandbox
has its own checks in `tools/sandbox/test/run_all.sh`; they need a test program builder that is not part of this release yet.

To try a change on a real program, install with `./install.sh --model PATH/TO/MODEL.nmw` and run
`neno run --time 15 examples/hello.neno`.

## The rule that must not break

**The model emits the bytes. The shell never emits app code.**

The shell may split the source into lines, give context to the model, format, pad, place the pieces, link, and check. It
must never choose or write a byte of the code that runs your program. No pull request that replaces the model with
generated source code, a template that fills in operands, or a normal compiler step will be accepted, even if it works
better. The binary format rule is the same: no operand is computed, counted, numbered by position or bit-packed.

Other things we hold to:

- The same source, lock file, model and shell version give the same code for each statement.
- No size limits inside a block, and no refusing output: unclear input gets an automatic fix or a "did you mean" to confirm.
- Neno has no third party code compiled into it. Do not add any without asking first.
- Do not commit model files, data sets, or build outputs. Models go to Hugging Face.
- A claim about speed or accuracy needs the command that produced it and the model sha256.

## Style

Plain words in text and comments, UK spelling, no dashes in prose. Keep functions small and tests next to the code they
test.

## Sign your work (DCO)

Every commit must carry a sign-off line saying you have the right to submit it under the licence of the file you changed
(the Developer Certificate of Origin, https://developercertificate.org). Add it with `git commit -s`:

```
Signed-off-by: Your Name <your-address>
```

Contributions are under Apache-2.0. See LICENSE.

## Reporting a security problem

Do not use a public issue. See SECURITY.md. Miscompiles count as security bugs.
