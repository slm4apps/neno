#!/bin/bash
# Build examples/hello.neno with the installed `neno` (the model writes the code), run it in the sandbox
# for a short time and send it a request. Install first with ./install.sh (see README.md).
#
#   examples/run-hello.sh [SECONDS]          how long the server runs (default 20)
#
# Other commands:
#   neno build examples/hello.neno            only build the executable
#   neno run examples/hello.neno              run it in the sandbox until Ctrl-C
#   tools/sandbox/neno-sandbox -t 15 BINARY   run any built binary safely
set -eu
here="$(cd "$(dirname "$0")/.." && pwd)"; cd "$here"
secs="${1:-20}"
command -v neno >/dev/null || { echo "neno is not installed: run ./install.sh first" >&2; exit 1; }
neno run --time "$secs" examples/hello.neno &
pid=$!
sleep 3
curl -s http://localhost:8080/ || true
echo
wait "$pid" || true
