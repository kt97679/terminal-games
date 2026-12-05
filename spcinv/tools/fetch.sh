#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the original SPCINV.SAV, into this folder, for compare.py and spcorig.py (spcinv.sh itself needs none of
# the original's files). It is not kept in the repository; it comes from rk6.dsk,
#   https://github.com/kotofay337/pdp11games
# at the commit these tools were checked with, checked by its SHA-256; if it is there and right, nothing is done.
# Needs python3, and curl or wget; uses ../../stalk/tools/rt11ls.py to read the disk.
#     sh spcinv/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
URL=https://raw.githubusercontent.com/kotofay337/pdp11games/2c64a21202f7a799655e0fc1dafb33774f2233a9/rk6.dsk
DSK=b49913eb820fd26f5c415d6ab9701a5b03bf4739fbf493382d050efa2cb72430
SAV=32d0e2e039a7525ac2989e63a28e742539e4c0fd3bebbb4038bd06ae216b234e
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
right() { [ -f "$1" ] && [ "$(sha "$1")" = "$2" ]; }    # FILE SHA256

if right SPCINV.SAV $SAV; then say "SPCINV.SAV there"; exit 0; fi
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
say "downloading $URL"
if command -v curl > /dev/null; then curl -fsSL -o "$t/rk6.dsk" "$URL" || die "the download failed"
else wget -q -O "$t/rk6.dsk" "$URL" || die "the download failed (no curl; wget)"; fi
[ "$(sha "$t/rk6.dsk")" = $DSK ] || die "rk6.dsk is not the one these tools were checked with"
python3 - "$t" << 'PY' || die "rk6.dsk: SPCINV.SAV not found"
import os, sys
sys.path.insert(0, os.path.join(os.getcwd(), '..', '..', 'stalk', 'tools'))
import rt11ls
t = sys.argv[1]
d, files = rt11ls.listing(os.path.join(t, 'rk6.dsk'))
found = [d[b * 512:(b + l) * 512] for n, b, l, dt in files if n == 'SPCINV.SAV']
assert len(found) == 1
open(os.path.join(t, 'SPCINV.SAV'), 'wb').write(found[0])
PY
right "$t/SPCINV.SAV" $SAV || die "SPCINV.SAV is not the one these tools were checked with"
mv "$t/SPCINV.SAV" .; say "SPCINV.SAV taken from rk6.dsk"
