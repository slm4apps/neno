#!/usr/bin/env bash
# Builds dist/neno-VERSION-source.tar.gz: the source the installer builds from when it cannot download a
# prebuilt bundle. It holds every tracked file except the two installers (they carry this archive's sha256,
# so they cannot be inside it). Same bytes every time for the same files.
# Prints the sha256 and the line to paste into install.sh.
# usage: tools/release/source.sh [VERSION]
set -eu
here="$(cd "$(dirname "$0")/.." && cd .. && pwd)"
ver="${1:-0.1.0}"
out="$here/dist"
name="neno-$ver-source.tar.gz"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
stage="$work/neno-$ver"
mkdir -p "$stage" "$out"
( cd "$here" && git ls-files | grep -v -e '^install\.sh$' -e '^install\.ps1$' ) > "$work/files.txt"
while IFS= read -r f; do
  mkdir -p "$stage/$(dirname "$f")"
  cp -p "$here/$f" "$stage/$f"
done < "$work/files.txt"
find "$stage" -exec touch -t 202601010000 {} +
( cd "$work" && find "neno-$ver" -type f | LC_ALL=C sort ) > "$work/list.txt"
if tar --version 2>/dev/null | grep -qi gnu; then own=(--owner=0 --group=0 --numeric-owner --format=ustar); else own=(--format ustar --uid 0 --gid 0 --uname root --gname root); fi
tar "${own[@]}" -cf - -C "$work" -T "$work/list.txt" | gzip -n -9 > "$out/$name"
if command -v shasum >/dev/null 2>&1; then sha="$(shasum -a 256 "$out/$name" | cut -d' ' -f1)"; else sha="$(sha256sum "$out/$name" | cut -d' ' -f1)"; fi
echo "built:  $out/$name ($(wc -c < "$out/$name" | tr -d ' ') bytes)"
echo "sha256: $sha"
echo "paste into install.sh:"
echo "  SOURCE_SHA256=\"$sha\""
