#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the original, from the DECUS VAX SIG tape of fall 1983 (VAX83C), directory [HARRIS], as digiater.nl's
# OpenVMS archive serves it: TYPIST.BAS (the program), TYPIST (its lessons, which typist.sh carries as they are),
# TYPIST.DOC and AAAREADME.TXT - into typist/tools/orig/, each checked by its SHA-256; files already there and
# right are left alone. They are not kept in the repository. If the download is not possible here, get the files
# by hand from the address below and put them in typist/tools/orig/: this script then checks them. Needs curl or
# wget, and sha256sum or python3.
#     sh typist/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
URL=https://www.digiater.nl/openvms/decus/vax83c/harris
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() {
    if command -v sha256sum > /dev/null; then sha256sum "$1" | cut -d' ' -f1
    else python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; fi
}
get() { # get NAME SHA256
    if [ -f "orig/$1" ] && [ "$(sha "orig/$1")" = "$2" ]; then return; fi
    [ -f "orig/$1" ] && die "orig/$1 is not the one these tools were checked with (SHA-256 $2)"
    say "downloading $URL/$1"
    if command -v curl > /dev/null; then curl -fsSL -o "orig/$1.part" "$URL/$1" || die "the download of $1 failed"
    else wget -q -O "orig/$1.part" "$URL/$1" || die "the download of $1 failed (no curl; wget)"; fi
    [ "$(sha "orig/$1.part")" = "$2" ] || { rm -f "orig/$1.part"; die "$1 is not the one these tools were checked with"; }
    mv "orig/$1.part" "orig/$1"
}
mkdir -p orig
get typist.bas f0368d5052348e5007f4b533ba3d07ca0c8aec422b83cdff5f69c821b8071112
get typist 3e00ff7714006e41d15ae471c2dee868fc0a373153abbbecf9a7bfb645087d37
get typist.doc 96f5d4e3977e0e6838c5ce3cc4ba0d8a2ae7cfe998a77b3ea918a6dd2918ea9d
get aaareadme.txt 2893436ffc4e379eb2c73bb6ebedd93fd08dca00b7d3ea113b14814d7be54b93
say "typist/tools/orig/typist.bas, typist, typist.doc and aaareadme.txt there"
