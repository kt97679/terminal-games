#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""listing.py - the program's code as a listing: ../../stalk/tools/disasm/pdp11dis.py traced from the start, then
again from every gap after an RTS, a JMP, a BR or a HALT that does not look like text, till no new code is found.
Routines (called) are S<address>, jumped to L<address>; the gaps are marked. Text may come out as code here and
there (the runtime's messages): the listing is for reading, with the program run beside it.

    listing.py [STADO.SAV [LO HI]] > stado.dis      (LO HI: the octal range searched for gaps, 1000 30000)
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools', 'disasm'))
import pdp11dis as P

sav = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'STADO.SAV')
img = P.Image(open(sav, 'rb').read())
lo, hi = (int(sys.argv[2], 8), int(sys.argv[3], 8)) if len(sys.argv) > 3 else (0o1000, 0o30000)
starts = [img.w(0o40)]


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
    txt, ln = code[a]
    if prev is not None and a != prev:
        print('        ; ---- gap %o-%o' % (prev, a))
    lab = ('S%o:' % a) if a in calls else (('L%o:' % a) if a in labels or a in starts else '')
    raw = ' '.join('%06o' % img.w(a + i) for i in range(0, ln, 2))
    print('%06o %-22s %-9s %s' % (a, raw, lab, txt))
    prev = a + ln
