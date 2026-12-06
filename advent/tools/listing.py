#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""listing.py - the program's code as listings, part by part: ../../stalk/tools/disasm/pdp11dis.py (with its FP11
instructions) traced from the FORTRAN routines' entries (JSR R4,6674 and a descriptor: the body starts 6 bytes on),
then again from every gap after an RTS, a JMP, a BR or a HALT that does not look like text. ADVENT.SAV is overlaid:
the root (the runtime, and from 21134 the main program's stub and the routines SPEAK, VOCAB, GETIN, YES, RND,
SAVEGM, RSTRGM ...) up to 060540, and two overlays read to 060540 by the table at 1104 - 1 the start (block 061,
04021 words: AINDX.DAT read, the objects' and verbs' numbers found with VOCAB, the random numbers seeded), 2 the
main program, Woods' (block 072, 020027 words). Routines (called) are S<address>, jumped to L<address>.

    listing.py N [ADVENT.SAV] > part.dis       (N: 0 the root's routines, 1 or 2 an overlay)
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools', 'disasm'))
import pdp11dis as P

part = int(sys.argv[1]) if len(sys.argv) > 1 else 2
d = open(sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, 'ADVENT.SAV'), 'rb').read()
mem = bytearray(65536)
mem[:0o60540] = d[:0o60540]
if part:
    blk, wc = {1: (0o61, 0o4021), 2: (0o72, 0o20027)}[part]
    mem[0o60540:0o60540 + 2 * wc] = d[blk * 512:blk * 512 + 2 * wc]
    lo, hi = 0o60540, 0o60540 + 2 * wc
else:
    lo, hi = 0o21134, 0o31372
img = P.Image(bytes(mem))
starts = [a + 6 for a in range(lo, hi, 2)
          if img.w(a) == 0o004467 and (a + 4 + img.w(a + 2)) & 0xffff == 0o6674]


def text_like(a, b):
    bs = img.d[a:b]
    return len(bs) > 0 and sum(32 <= c < 127 or c in (0, 10, 13) for c in bs) / len(bs) > 0.9


while True:
    code, labels, calls = P.trace(img, starts)
    new, prev = [], None
    for a in sorted(code):
        txt, ln = code[a]
        if prev is not None and a != prev and lo <= prev < hi:
            ptxt = code[prev_a][0]
            if ptxt.startswith(('RTS', 'JMP', 'BR ', 'HALT')) and not text_like(prev, a):
                t = P.decode(img, prev)[0]
                if not t.startswith(('.WORD', '???')) and prev not in starts:
                    new.append(prev)
        prev, prev_a = a + ln, a
    if not new:
        break
    starts += new
prev = None
for a in sorted(code):
    if not lo <= a < hi:
        continue
    txt, ln = code[a]
    if prev is not None and a != prev:
        print('        ; ---- gap %o-%o' % (prev, a))
    lab = ('S%o:' % a) if a in calls else (('L%o:' % a) if a in labels or a in starts else '')
    raw = ' '.join('%06o' % img.w(a + i) for i in range(0, ln, 2))
    print('%06o %-22s %-9s %s' % (a, raw, lab, txt))
    prev = a + ln
