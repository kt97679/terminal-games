#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the original paper tape of Spacewar! 3.1, spacewar3.1_24-sep-62.bin (Steve Russell's tape box, via
# bitsavers.org), into this folder, for pdp1.py, mkstars.py and compare.py (spacewar.sh itself needs none of it).
# It is not kept in the repository; it comes from the mirror of the Spacewar! Critical Code Studies project,
#   https://github.com/spacewar1962/spacewar  (sources/SteveRussell_box1/)
# at the commit these tools were checked with, checked by its SHA-256; if it is there and right, nothing is done.
# The original is http://bitsavers.org/bits/DEC/pdp1/papertapeImages/20031202/SteveRussell_box1/ (the same bytes).
# Needs python3, and curl or wget.
#     sh spacewar/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
URL=https://raw.githubusercontent.com/spacewar1962/spacewar/7de2afa2aaa85a7272c9219433f2838d1c484e7e/sources/SteveRussell_box1/spacewar3.1_24-sep-62.bin
BIN=e4e8240433f167e3b82be5967965ebd21e8593cfe7e8896f100de74abfd064a0
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
right() { [ -f "$1" ] && [ "$(sha "$1")" = "$2" ]; }    # FILE SHA256

if right spacewar3.1_24-sep-62.bin $BIN; then say "spacewar3.1_24-sep-62.bin there"; exit 0; fi
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
say "downloading $URL"
if command -v curl > /dev/null; then curl -fsSL -o "$t/tape.bin" "$URL" || die "the download failed"
else wget -q -O "$t/tape.bin" "$URL" || die "the download failed (no curl; wget)"; fi
right "$t/tape.bin" $BIN || die "the tape is not the one these tools were checked with"
mv "$t/tape.bin" spacewar3.1_24-sep-62.bin
say "spacewar3.1_24-sep-62.bin fetched"
