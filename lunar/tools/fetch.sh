#!/bin/sh
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
# fetch.sh - the originals, into this folder, for pdp8.py, lunarorig.py, fptest.py and compare.py (lunar.sh itself
# needs none of them):
#   focal69.bin    FOCAL, 1969: DEC's paper tape (BIN format), the one SIMH loads
#   lunar1969.fc   LUNAR as the listing of 1969 has it, made from lunar-lander.fc (see below)
# They are not kept in the repository (their copyright is not known); they come from
#   https://github.com/jhinrichsen/lunar-lander  (simh/focal69.bin, lunar-lander.fc; doc/ has the scans)
# at the commit these tools were checked with, checked by their SHA-256; a file already there and right is kept.
# The same tape is in the PiDP-8/I project (media/copytoUSBsticks/focal69.pt), FOCAL's sources too (src/focal69).
#
# lunar-lander.fc is a transcription of the 1969 listing (doc/LunarLanderListing.jpg) that differs from it in
# places; they are put back as the listing has them, its spaces measured on the scan (a character is 29.8 dots
# wide there) and checked against the printed games' columns: the strings in 02.10 and 02.20 (no commas after
# them; "           " of eleven spaces before FITR(A)), 03.40's N+S*K-M (not (N+S*K)-M: FOCAL rounds it
# otherwise), "AT"L and "OF"W, " M.P.H.", no "!" after 05.50 to 05.81's messages, " FT. DEEP", 08.10's M*G/Z*K.
#
# Needs python3, and curl or wget.
#     sh lunar/tools/fetch.sh            (from anywhere)
set -eu
cd "$(dirname "$0")"
URL=https://raw.githubusercontent.com/jhinrichsen/lunar-lander/a36955fb1f6be3ffe5c1bbc46c3363f45897c802
BIN=85600111862f6f7d781281edb3d27ddd8fab5a9d3226223113cb7416fcd417e9
FC=9d7bd0bf18ca0545200ab8214966bce412f1d8677dca9f403d5d4037f7210975
LISTING=5f679897b221f32ca0788e76834b152daabee516be9fab052f56f33416eb2b9c
say() { echo "fetch: $*"; }
die() { echo "fetch: STOP - $*" >&2; exit 1; }
sha() { python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$1"; }
right() { [ -f "$1" ] && [ "$(sha "$1")" = "$2" ]; }    # FILE SHA256
get() {     # URL FILE
    say "downloading $1"
    if command -v curl > /dev/null; then curl -fsSL -o "$2" "$1" || die "the download failed"
    else wget -q -O "$2" "$1" || die "the download failed (no curl; wget)"; fi
}

t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
if right focal69.bin $BIN; then say "focal69.bin there"; else
    get "$URL/simh/focal69.bin" "$t/focal69.bin"
    right "$t/focal69.bin" $BIN || die "focal69.bin is not the one these tools were checked with"
    mv "$t/focal69.bin" focal69.bin
    say "focal69.bin fetched"
fi
if right lunar1969.fc $LISTING; then say "lunar1969.fc there"; exit 0; fi
get "$URL/lunar-lander.fc" "$t/lunar-lander.fc"
right "$t/lunar-lander.fc" $FC || die "lunar-lander.fc is not the one these tools were checked with"
python3 - "$t/lunar-lander.fc" "$t/lunar1969.fc" << 'PY'
import sys
text = open(sys.argv[1]).read()
fixes = [('T "    ",%3,L,"       ",FITR(A),"  ",%4,', 'T "    "%3,L,"           "FITR(A),"  "%4,'),
         ('%6.02,"       ",3600*V,"    ",%6.01,', '%6.02,"       "3600*V,"    "%6.01,'),
         ('I ((N+S*K)-M)3.5', 'I (N+S*K-M)3.5'),
         ('"FUEL OUT AT",L,', '"FUEL OUT AT"L,'),
         ('"ON THE MOON AT",L,', '"ON THE MOON AT"L,'),
         ('"IMPACT VELOCITY OF",W,"M.P.H."!,"FUEL', '"IMPACT VELOCITY OF"W," M.P.H."!"FUEL'),
         ('BETTER)"!;', 'BETTER)";'), ('POOR LANDING"!;', 'POOR LANDING";'), ('LUCK"!;', 'LUCK";'),
         ('OXYGEN"!;', 'OXYGEN";'),
         ('CRATER",W*.277777," FT.DEEP"', 'CRATER"W*.277777," FT. DEEP"'),
         ('M*G/(Z*K))/2', 'M*G/Z*K)/2')]
for a, b in fixes:
    assert text.count(a) == 1, a
    text = text.replace(a, b)
open(sys.argv[2], 'w').write(''.join(ln + '\n' for ln in text.split('\n') if ln.strip()))
PY
right "$t/lunar1969.fc" $LISTING || die "lunar1969.fc did not come out as the listing"
mv "$t/lunar1969.fc" lunar1969.fc
say "lunar1969.fc made"
