#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""List / extract files from an RT-11 disk image."""
import struct, sys, os
R50 = " ABCDEFGHIJKLMNOPQRSTUVWXYZ$.%0123456789"
def r50(w):
    return R50[w // 1600] + R50[(w // 40) % 40] + R50[w % 40]
def words(b, off, n):
    return struct.unpack_from('<%dH' % n, b, off)
def listing(img):
    d = open(img, 'rb').read()
    seg, out = 1, []
    while seg:
        off = (6 + (seg - 1) * 2) * 512
        total, nxt, high, extra, start = words(d, off, 5)
        p, blk = off + 10, start
        while True:
            st, n1, n2, t, ln, jc, dt = words(d, p, 7)
            if st & 0o4000: break
            name = (r50(n1) + r50(n2)).strip() + '.' + r50(t).strip()
            if st & 0o2000:
                y = ((dt & 0o37) + 1972) + ((dt >> 14) & 3) * 32
                out.append((name, blk, ln, f'{(dt>>5)&0o37:02d}-{(dt>>10)&0o17:02d}-{y}' if dt else ''))
            blk += ln
            p += 14 + extra
        seg = nxt
    return d, out
if __name__ == '__main__':
    d, files = listing(sys.argv[1])
    for n, b, l, dt in files:
        if len(sys.argv) > 2 and any(n.upper().startswith(x.upper()) for x in sys.argv[2:]):
            open(n, 'wb').write(d[b * 512:(b + l) * 512]); print('extracted', n)
        else:
            print(f'{n:12s} start={b:5d} len={l:4d} {dt}')
