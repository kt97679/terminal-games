#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - Tom Almy's Super Star Trek: its sst.doc into sst/almy.doc (where almy.sh's HELP <command> reads it),
# its C source into sst/tools/almy/c/ (for logic.py). Neither is kept in the repository; they come from a copy of his 2015 sources on
# GitHub, at the commit the tools were checked with, and each file is checked by its SHA-256; files already there
# and right are left alone. Needs curl or wget, and sha256sum or python3.
#     sh sst/tools/almy/fetch.sh       (from anywhere)
set -eu
cd "$(dirname "$0")"
BASE=https://raw.githubusercontent.com/agiacalone/super-startrek/f068799f7e8721ce9ade850d4dd56708ddb8f147
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() {
    if command -v sha256sum > /dev/null; then sha256sum "$1" | cut -d' ' -f1
    else python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; fi
}
get() { # get NAME SHA256 DEST
    if [ -f "$3" ] && [ "$(sha "$3")" = "$2" ]; then return; fi
    say "downloading $1"
    if command -v curl > /dev/null; then curl -fsSL -o "$3.part" "$BASE/$1" || die "the download of $1 failed"
    else wget -q -O "$3.part" "$BASE/$1" || die "the download of $1 failed (no curl; wget)"; fi
    [ "$(sha "$3.part")" = "$2" ] || { rm -f "$3.part"; die "$1 is not the one these tools were checked with"; }
    mv "$3.part" "$3"
}
mkdir -p c
get sst.doc d4ac6f237f25cfa97f28086891b298402b43e96eb4817d8ee21d46c47db3b54d ../../almy.doc
while read -r f h; do get "$f" "$h" "c/$f"; done << 'EOF'
ai.c 257dc39ef6d16d49d9783158ba0a932a2342c3cebf0bb6b02460333fc6897c9a
battle.c 87b38ae46f6dba2f122f32edf5d37716f4a584a640a35fdc191a1caf2dd22087
events.c 033df72657dfc1f21f9e2d95fe0dc3c9816b870776f8081a6e8f1405575ccfc4
finish.c 7e51d0d3c548f450b6e20cc9c91e7fc42dccb20cc98815fe5684172475b6cfba
moving.c f46b8b148f5e57eb4faf3c13f1ffc8f25ee88bb76db55e61878f5661ea0c62f1
osx.c cbb072f00acec815250d42af2c4131789b136e35dafb7879d12ba6d0ba3e4383
planets.c 37c90d3ec6891a325b963a896b4fc50f4b5ddd6af65e3cb7a760374ded02b8eb
reports.c 99748dee1dd2bf664d1ec2413054682f4ba82f7e5a89f80dd3cb8155d87a2d77
setup.c 49321f9fee626cbb4632ffb0ed22fd631b5f5c27b1d7aab572e4f86826a47c96
sst.c e348aa9a78f11a08f001a62c2a1e4c8c002addc25486ce2e9c374eef33883398
sst.h 0fa1613913424e489392020eef3924b3068f6e60429bd80b595a3d73aa253ec3
EOF
say "sst/almy.doc and sst/tools/almy/c/ there"
