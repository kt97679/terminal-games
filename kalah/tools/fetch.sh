#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the original KALAH.SAV, into this folder. It is not kept in the repository (its copyright is not known);
# it comes from games.dsk in disks.zip of the soviet-tetris project,
#   https://github.com/corkscrewey/soviet-tetris/releases/tag/files
# and is checked by its SHA-256 against the one the tools were checked with; if it is there and right, nothing is
# done. Needs python3, and curl or wget; uses ../../stalk/tools/rt11ls.py to read the disk.
#     sh kalah/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
URL=https://github.com/corkscrewey/soviet-tetris/releases/download/files/disks.zip
ZIP=b7a6e6ab83457cd7f6c99b9d08ef5eb8536ca7b561870a4c742f2f30cd0a1217
KALAH=d9d349d9661000fa47eb9abb03b841931a1da50a8f557539ad9611cfd9c2dce2
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
right() { [ -f "$1" ] && [ "$(sha "$1")" = "$2" ]; }    # FILE SHA256

if right KALAH.SAV $KALAH; then say "KALAH.SAV there"
else
    t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
    say "downloading $URL"
    if command -v curl > /dev/null; then curl -fsSL -o "$t/disks.zip" "$URL" || die "the download failed"
    else wget -q -O "$t/disks.zip" "$URL" || die "the download failed (no curl; wget)"; fi
    [ "$(sha "$t/disks.zip")" = $ZIP ] || die "disks.zip is not the one these tools were checked with"
    python3 - "$t" << 'EOF' || die "games.dsk: KALAH.SAV not found"
import os, sys, zipfile
sys.path.insert(0, os.path.join(os.getcwd(), '..', '..', 'stalk', 'tools'))
import rt11ls
t = sys.argv[1]
open(os.path.join(t, 'games.dsk'), 'wb').write(zipfile.ZipFile(os.path.join(t, 'disks.zip')).read('games.dsk'))
d, files = rt11ls.listing(os.path.join(t, 'games.dsk'))
found = [d[b * 512:(b + l) * 512] for n, b, l, dt in files if n == 'KALAH.SAV']
assert len(found) == 1
open(os.path.join(t, 'KALAH.SAV'), 'wb').write(found[0])
EOF
    right "$t/KALAH.SAV" $KALAH || die "KALAH.SAV is not the one these tools were checked with"
    mv "$t/KALAH.SAV" .; say "KALAH.SAV taken from games.dsk"
fi
say "DONE - the tools can run (README.md)"
