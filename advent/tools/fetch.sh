#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the original ADVENT.SAV and its AINDX.DAT and ATEXT.DAT, into this folder, for adventorig.py, mkdata.py
# and compare.py, and ASAVE.DAT, a game saved in 1994 (copy it to ~/.advent to go on with it in advent.sh). They
# are not kept in the repository (their copyright is not known); they come from rk6.dsk,
#   https://github.com/kotofay337/pdp11games
# at the commit these tools were checked with, checked by their SHA-256; a file already there and right is kept.
# Needs python3, and curl or wget; uses ../../stalk/tools/rt11ls.py to read the disk.
#     sh advent/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
URL=https://raw.githubusercontent.com/kotofay337/pdp11games/2c64a21202f7a799655e0fc1dafb33774f2233a9/rk6.dsk
DSK=b49913eb820fd26f5c415d6ab9701a5b03bf4739fbf493382d050efa2cb72430
FILES="ADVENT.SAV:62495df93ac03919a101c5600d9cfbb3a8ec8a35c31d454a2ba0273be9a15351 AINDX.DAT:9004f2e8cfe8414e524e758bdda2b48ce8bdfcb3fe7dca015230a8958cdf769e ATEXT.DAT:3d640d17653c686bf18fbd717b09dcb27e92689bb35f70c6b2d608ac2a77e2e4
ASAVE.DAT:9863f68e25526d71e3396b5a0d2c4ce4bc1a1f94236d4e83d36e1a3c08ce21fa"
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
right() { [ -f "$1" ] && [ "$(sha "$1")" = "$2" ]; }    # FILE SHA256

missing=''
for f in $FILES; do right "${f%%:*}" "${f#*:}" || missing="$missing ${f%%:*}"; done
if [ -z "$missing" ]; then say "ADVENT.SAV, AINDX.DAT, ATEXT.DAT, ASAVE.DAT there"; exit 0; fi
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
say "downloading $URL"
if command -v curl > /dev/null; then curl -fsSL -o "$t/rk6.dsk" "$URL" || die "the download failed"
else wget -q -O "$t/rk6.dsk" "$URL" || die "the download failed (no curl; wget)"; fi
[ "$(sha "$t/rk6.dsk")" = $DSK ] || die "rk6.dsk is not the one these tools were checked with"
for name in $missing; do
    python3 - "$t" "$name" << 'PY' || die "rk6.dsk: $name not found"
import os, sys
sys.path.insert(0, os.path.join(os.getcwd(), '..', '..', 'stalk', 'tools'))
import rt11ls
t, name = sys.argv[1], sys.argv[2]
d, files = rt11ls.listing(os.path.join(t, 'rk6.dsk'))
found = [d[b * 512:(b + l) * 512] for n, b, l, dt in files if n == name]
assert len(found) == 1
open(os.path.join(t, name), 'wb').write(found[0])
PY
    for f in $FILES; do [ "${f%%:*}" = "$name" ] && sum=${f#*:}; done
    right "$t/$name" "$sum" || die "$name is not the one these tools were checked with"
    mv "$t/$name" .; say "$name taken from rk6.dsk"
done
