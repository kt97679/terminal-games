#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the original: SST.SAV (the game, RT-11 FORTRAN IV) and SST.DOC (its manual), from dbit.com's
# pub/pdp11/rt11/games, into sst/tools/orig/ as sst.sav and sst.doc - each checked by its SHA-256; files already
# there and right are left alone. Neither is kept in the repository. If the download is not possible here, get
# the two files by hand from the address below (in binary mode) and put them in sst/tools/orig/: this script
# then checks them. Needs curl or wget, and sha256sum or python3.
#     sh sst/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
BASE=http://www.dbit.com/pub/pdp11/rt11/games
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() {
    if command -v sha256sum > /dev/null; then sha256sum "$1" | cut -d' ' -f1
    else python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; fi
}
get() { # get NAME SHA256
    if [ -f "orig/$1" ] && [ "$(sha "orig/$1")" = "$2" ]; then return; fi
    [ -f "orig/$1" ] && die "orig/$1 is not the one these tools were checked with (SHA-256 $2)"
    say "downloading $BASE/$1"
    if command -v curl > /dev/null; then curl -fsSL -o "orig/$1.part" "$BASE/$1" || die "the download of $1 failed"
    else wget -q -O "orig/$1.part" "$BASE/$1" || die "the download of $1 failed (no curl; wget)"; fi
    [ "$(sha "orig/$1.part")" = "$2" ] || { rm -f "orig/$1.part"; die "$1 is not the one these tools were checked with"; }
    mv "orig/$1.part" "orig/$1"
}
mkdir -p orig
get sst.sav c70e80a37af815e2da8d46d4f825ad4ccdc2e3b080ba45a617034dc2a3f045b7
get sst.doc 61c23eff6b7f1b92966b0f101628e56f9d199309c6ffbc9acce5a84b798e5824
say "sst/tools/orig/sst.sav and sst.doc there"
