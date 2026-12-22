# Security policy

## What counts as a security bug in Neno

Neno is a compiler: a small model writes the machine code for your program. So two kinds of problem count here.

1. Ordinary security bugs in the shell, the plugins (HTTP, JSON, storage, passwords and tokens) or the sandbox script.
   Examples: a request that crashes a built program or reads memory it should not, a way to forge a token, a way to
   leave the sandbox of `neno run`, a path in the static file server that reaches outside the served folder.
2. **A miscompile.** If the model emits code that does something other than what your source line says, and the checks in
   the shell do not catch it, that is a security bug, not only a quality bug. A program that quietly does the wrong thing
   (skips a check, stores the wrong field, opens a route you did not write) can hurt the people who use it. Report these
   the same way as any other security bug.

A build that stops with a message ("fix" or "ask" answer, a unit the validator refused) is the checks working. It is
not a security bug, but a good bug report if the message was wrong or unclear.

## How to report

Please do not open a public issue for a security bug. Use the private report form instead: on `https://github.com/slm4apps/neno`, open the Security tab and choose "Report a vulnerability". Or email admin@slm4apps.org.

Include:

- the version (`neno --version`, all lines) and the sha256 of your model file (`shasum -a 256 PATH/TO/MODEL.nmw`);
- your machine (operating system and chip) and C compiler;
- for a miscompile: the source line or lines, the output of `neno build FILE.neno --show`, what you expected, and what the
  program did instead;
- for a plugin or sandbox bug: the smallest source that shows it, the request or input that triggers it, and what
  happened;
- whether anyone else knows about it, and any date by which you plan to speak about it.

## What you can expect

- We acknowledge your report within 7 days.
- We tell you whether we can reproduce it, and what we plan to do, within 7 days after that.
- For a miscompile we add the case to the release gate, add a validator rule or retrain where needed, and publish a fix
  and an advisory when the problem could affect programs that people have already built.
- We credit you in the advisory if you want that.

## Supported versions

The latest release and the latest model file get fixes.

## Running programs built with Neno

For a program that faces the internet:

- Set `NENO_HOST=127.0.0.1` so the program listens on this machine only (it listens on all interfaces by default).
- Put a reverse proxy in front for TLS.
- Set `NENO_SECRET` yourself. See the README and `docs/settings.md` (every setting and its default).
