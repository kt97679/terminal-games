#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the original KOSMOS.SAV, into this folder. It is not kept in the repository (its copyright is not
# known). PATRUL.SAV comes from games.dsk in disks.zip of the soviet-tetris project,
#   https://github.com/corkscrewey/soviet-tetris/releases/tag/files
# and kosmos.patch makes KOSMOS.SAV of the symbol games disk out of it (they differ in some texts and the death
# ray's password); both are checked by their SHA-256. If KOSMOS.SAV is there and right, nothing is done.
# Needs python3, and curl or wget; uses ../../stalk/tools/rt11ls.py to read the disk.
#     sh patrul/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
URL=https://github.com/corkscrewey/soviet-tetris/releases/download/files/disks.zip
ZIP=b7a6e6ab83457cd7f6c99b9d08ef5eb8536ca7b561870a4c742f2f30cd0a1217
PATRUL=f2412f4ad43a7df3e3100b815abaf9407a387b983fc668d282b0558a1abf5430
KOSMOS=d2163c4cb2b05c11d7d0acd8610ec8fe19dd0c941b035045759690a63b8cc01c
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
right() { [ -f "$1" ] && [ "$(sha "$1")" = "$2" ]; }    # FILE SHA256

if right KOSMOS.SAV $KOSMOS; then say "KOSMOS.SAV there"
else
    t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
    say "downloading $URL"
    if command -v curl > /dev/null; then curl -fsSL -o "$t/disks.zip" "$URL" || die "the download failed"
    else wget -q -O "$t/disks.zip" "$URL" || die "the download failed (no curl; wget)"; fi
    [ "$(sha "$t/disks.zip")" = $ZIP ] || die "disks.zip is not the one these tools were checked with"
    python3 - "$t" << 'PY' || die "games.dsk: PATRUL.SAV not found"
import os, sys, zipfile
sys.path.insert(0, os.path.join(os.getcwd(), '..', '..', 'stalk', 'tools'))
import rt11ls
t = sys.argv[1]
open(os.path.join(t, 'games.dsk'), 'wb').write(zipfile.ZipFile(os.path.join(t, 'disks.zip')).read('games.dsk'))
d, files = rt11ls.listing(os.path.join(t, 'games.dsk'))
found = [d[b * 512:(b + l) * 512] for n, b, l, dt in files if n == 'PATRUL.SAV']
assert len(found) == 1
open(os.path.join(t, 'PATRUL.SAV'), 'wb').write(found[0])
PY
    right "$t/PATRUL.SAV" $PATRUL || die "PATRUL.SAV is not the one these tools were checked with"
    python3 - "$t" << 'PY'
import os, sys
t = sys.argv[1]
d = bytearray(open(os.path.join(t, 'PATRUL.SAV'), 'rb').read())
for line in open('kosmos.patch'):
    if line.strip() and not line.startswith('#'):
        off, data = line.split()
        b = bytes.fromhex(data)
        d[int(off, 8):int(off, 8) + len(b)] = b
open(os.path.join(t, 'KOSMOS.SAV'), 'wb').write(d)
PY
    right "$t/KOSMOS.SAV" $KOSMOS || die "the patched KOSMOS.SAV is not the one these tools were checked with"
    mv "$t/KOSMOS.SAV" .; say "KOSMOS.SAV made from games.dsk's PATRUL.SAV"
fi
say "DONE - the tools can run (README.md)"
