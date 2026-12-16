# Changelog

## 0.1.0, first public release

Release notes for 0.1.0 are this entry.

The first public version of Neno, the model + runtime edition: an English-like language for backend servers and a
compiler shell that reads each statement with a small model, which writes the call chunks for it, and links them with a
C runtime into one native program. Every setting and its default is in `README.md` and `docs/settings.md`.

- `neno build`, `neno run`, `neno dev`, `neno info`, `neno help` and `neno --version`.
- Tables, routes, JSON replies, validation, sign up and login, and serving a folder of static files.
- Host: macOS on Apple silicon, Linux (x86-64, arm64) and Windows 11 (x86-64). Targets: macOS arm64, Linux arm64 and Android arm64.
- Example apps in `examples/`.
