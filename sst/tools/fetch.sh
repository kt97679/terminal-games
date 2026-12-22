#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the original: SST.SAV (the game, RT-11 FORTRAN IV) and SST.DOC (its manual), from dbit.com's
# pub/pdp11/rt11/games, into sst/tools/orig/ as sst.sav and sst.doc; and the citation SST chains to, which is not
# there: PLAQUE.FTN of the RSX-11 build on the DECUS RSX SIG tape of spring 1978, and PLAQUE.DAT, a citation
# printed by a later (VMS) build of it, from ibiblio's PDP-11 archive - each checked by its SHA-256; files
# already there and right are left alone. None is kept in the repository. If the download is not possible here,
# get the files by hand from the addresses below (in binary mode) and put them in sst/tools/orig/: this script
# then checks them. Needs curl or wget, and sha256sum or python3.
#     sh sst/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
DBIT=http://www.dbit.com/pub/pdp11/rt11/games
PDP11=http://www.ibiblio.org/pub/academic/computer-science/history/pdp-11
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() {
    if command -v sha256sum > /dev/null; then sha256sum "$1" | cut -d' ' -f1
    else python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; fi
}
get() { # get NAME SHA256 DIRECTORY-URL
    if [ -f "orig/$1" ] && [ "$(sha "orig/$1")" = "$2" ]; then return; fi
    [ -f "orig/$1" ] && die "orig/$1 is not the one these tools were checked with (SHA-256 $2)"
    say "downloading $3/$1"
    if command -v curl > /dev/null; then curl -fsSL -o "orig/$1.part" "$3/$1" || die "the download of $1 failed"
    else wget -q -O "orig/$1.part" "$3/$1" || die "the download of $1 failed (no curl; wget)"; fi
    [ "$(sha "orig/$1.part")" = "$2" ] || { rm -f "orig/$1.part"; die "$1 is not the one these tools were checked with"; }
    mv "orig/$1.part" "orig/$1"
}
mkdir -p orig
get sst.sav c70e80a37af815e2da8d46d4f825ad4ccdc2e3b080ba45a617034dc2a3f045b7 $DBIT
get sst.doc 61c23eff6b7f1b92966b0f101628e56f9d199309c6ffbc9acce5a84b798e5824 $DBIT
get plaque.ftn 9c4c1cf5e99678445cbfceccec35d892ee847263ab0963f1d08cba312dbf1f2d $PDP11/rsx/decus/rsx78a/311274
get plaque.dat 51af9345e2498d5ab18fd58dbe4ee728ce32a290580b1df7f3aedcd85e1d34f3 $PDP11/trek
say "sst/tools/orig/sst.sav, sst.doc, plaque.ftn and plaque.dat there"
