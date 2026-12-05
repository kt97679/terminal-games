#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - original/games.json: three games Alex Rembish recorded from the original LINES.EXE (the seed, every
# move with its two clock readings, the final score), from his reconstruction of Color Lines,
#   https://github.com/rembish/color-lines-game (tests/fixtures/games.json, BSD 3-Clause, (c) 2026 Alex Rembish)
# at the commit these tools were checked with, checked by its SHA-256; if it is there and right, nothing is done.
# Needs python3, and curl or wget. compare.py --original reads it.
#     sh lines/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
URL=https://raw.githubusercontent.com/rembish/color-lines-game/602c6c30b03f1a4163e2822ecb894fb240bc538e/tests/fixtures/games.json
GAMES=e63c167a8e92422c3ca467d65ada2026c81c0ff17ad12247f9a816dd73388f30
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
right() { [ -f "$1" ] && [ "$(sha "$1")" = "$2" ]; }    # FILE SHA256

mkdir -p original
if right original/games.json $GAMES; then say "original/games.json there"
else
    t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
    say "downloading $URL"
    if command -v curl > /dev/null; then curl -fsSL -o "$t/games.json" "$URL" || die "the download failed"
    else wget -q -O "$t/games.json" "$URL" || die "the download failed (no curl; wget)"; fi
    right "$t/games.json" $GAMES || die "games.json is not the one these tools were checked with"
    mv "$t/games.json" original/; say "original/games.json fetched"
fi
