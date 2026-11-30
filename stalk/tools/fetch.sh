#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the original games and what these tools make of them, into this folder. They are not kept in the
# repository (their copyright is not known); they come from the RT-11 disk images of the soviet-tetris project:
#   STALK.SAV, XONIX.SAV      games.dsk in disks.zip, https://github.com/corkscrewey/soviet-tetris/releases/tag/files
#   STALK.MEM                 unpack.py: STALK.SAV's memory after its own unpacker has run
#   disasm/stalk-full.dis     disasm/stalkdis.py: the annotated listing (disasm/v.py reads it)
#   strings.json              mkstrings.py: every message the game writes, with its address
# Each file is checked by its SHA-256 against the one the tools were checked with, and a step whose file is there
# and right is skipped: run it again, it does nothing and says so. Needs python3, and curl or wget.
#     sh stalk/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
URL=https://github.com/corkscrewey/soviet-tetris/releases/download/files/disks.zip
ZIP=b7a6e6ab83457cd7f6c99b9d08ef5eb8536ca7b561870a4c742f2f30cd0a1217
STALK=036441d0d350e9cc891c3f5c7979b9c569e0c09dc6e76102b8f7f20ba804526c
XONIX=5b45405471c2015bacb025d3c403174a874e44e62fd4ac59813757186bdbda27
MEM=124111acd795488fda2f070a6a2c7f9b87bff3eea839478d659b4706b8b03736
STRINGS=1d9b38aec033323bd99a7459c03de3b5f377ae5a08f47f1dc5375c82c20a088d
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
right() { [ -f "$1" ] && [ "$(sha "$1")" = "$2" ]; }    # FILE SHA256

if right STALK.SAV $STALK && right XONIX.SAV $XONIX; then say "STALK.SAV and XONIX.SAV there"
else
    t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
    say "downloading $URL"
    if command -v curl > /dev/null; then curl -fsSL -o "$t/disks.zip" "$URL" || die "the download failed"
    else wget -q -O "$t/disks.zip" "$URL" || die "the download failed (no curl; wget)"; fi
    [ "$(sha "$t/disks.zip")" = $ZIP ] || die "disks.zip is not the one these tools were checked with"
    python3 - "$t" << 'EOF' || die "games.dsk: STALK.SAV or XONIX.SAV not found"
import os, sys, zipfile
sys.path.insert(0, os.getcwd())
import rt11ls
t = sys.argv[1]
open(os.path.join(t, 'games.dsk'), 'wb').write(zipfile.ZipFile(os.path.join(t, 'disks.zip')).read('games.dsk'))
d, files = rt11ls.listing(os.path.join(t, 'games.dsk'))
found = {n: d[b * 512:(b + l) * 512] for n, b, l, dt in files if n in ('STALK.SAV', 'XONIX.SAV')}
assert len(found) == 2
for n, data in found.items():
    open(os.path.join(t, n), 'wb').write(data)
EOF
    right "$t/STALK.SAV" $STALK && right "$t/XONIX.SAV" $XONIX || die "STALK.SAV or XONIX.SAV is not the one these tools were checked with"
    mv "$t/STALK.SAV" "$t/XONIX.SAV" .; say "STALK.SAV and XONIX.SAV taken from games.dsk"
fi
if right STALK.MEM $MEM; then say "STALK.MEM there"
else python3 unpack.py > /dev/null && right STALK.MEM $MEM || die "unpack.py did not give the STALK.MEM expected"; say "STALK.MEM written"; fi
if [ -s disasm/stalk-full.dis ] && [ disasm/stalk-full.dis -nt STALK.MEM ] && [ disasm/stalk-full.dis -nt disasm/names.txt ]; then say "disasm/stalk-full.dis there"
else python3 disasm/stalkdis.py STALK.MEM disasm/names.txt > disasm/stalk-full.dis || die "disasm/stalkdis.py failed"; say "disasm/stalk-full.dis written"; fi
if right strings.json $STRINGS; then say "strings.json there"
else python3 mkstrings.py > /dev/null && right strings.json $STRINGS || die "mkstrings.py did not give the strings.json expected"; say "strings.json written"; fi
say "DONE - the tools can run (README.md)"
