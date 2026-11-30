#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Annotated disassembly of STALK.MEM (the unpacked STALK.SAV, loaded at 0).

usage: stalkdis.py STALK.MEM [names.txt] > stalk-full.dis

Follows the code like pdp11dis.trace, and also through the two case jump
tables, then annotates: strings and characters given to the write routines,
runtime routine names, R5 globals (named from names.txt: 'offset name' in
octal, one per line) and the case labels.
"""
import os, re, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pdp11dis as P

RUNTIME = {0o52224: 'write_char(c, width)', 0o52644: 'write_str(addr, len, width)',
           0o52306: 'write_int(v, width)', 0o52176: 'writeln', 0o53634: 'push_set_const',
           0o53452: 'in_set', 0o54316: 'proc_entry', 0o54346: 'proc_exit'}
# case tables: (jump address, table address, first value, entries, what is switched on)
TABLES = [(0o12740, 0o17452, 0o40, 0o137, 'map cell'), (0o20606, 0o35142, 0o56, 0o55, 'key'),
          (0o32744, 0o33334, 0o56, 0o14, 'direction key')]


def koi(b):
    out = []
    for c in b:
        c &= 0x7f
        if c >= 0x60:
            out.append(bytes([c | 0x80]).decode('koi8-r'))
        elif c >= 0x20:
            out.append(chr(c))
        elif c == 10:
            out.append('⏎')
        elif c != 13:
            out.append('·')
    return ''.join(out)


def chname(c):
    if 0x20 < c < 0x7f:
        return "'%s'" % koi([c])
    return {0x20: "' '"}.get(c, '%o' % c)


def main():
    img = P.Image(open(sys.argv[1], 'rb').read())
    names = {}
    if len(sys.argv) > 2:
        for line in open(sys.argv[2]):
            line = line.split('#')[0].split()
            if len(line) >= 2:
                names[int(line[0], 8)] = line[1]
    starts = [img.w(0o40)]
    cases = {}
    for jmp, tab, first, n, what in TABLES:
        for i in range(n):
            t = img.w(tab + 2 * i)
            starts.append(t)
            cases.setdefault(t, []).append(chname(first + i))
    code, labels, calls = P.trace(img, starts)
    for jmp, tab, first, n, what in TABLES:
        code[tab] = ('.CASE TABLE (%s, %d entries from %s)' % (what, n, chname(first)), 2 * n)
    addrs = sorted(code)
    prev = None
    hist = []
    for a in addrs:
        txt, ln = code[a]
        if prev is not None and a != prev:
            gap = img.d[prev:a]
            s = koi(gap)
            print('        ; ---- data %06o-%06o: %s' % (prev, a, s[:120]))
        if a in calls:
            print()
        lab = ('S%o:' % a) if a in calls else (('L%o:' % a) if a in labels else '')
        if a in cases:
            vals = cases[a]
            print('        ; case %s' % ' '.join(vals[:30]) + (' ...' if len(vals) > 30 else ''))
        note = ''
        m = re.search(r'JSR (?:PC|R[0-7]),([0-7]+)', txt)
        if m:
            t = int(m.group(1), 8)
            if t in RUNTIME:
                note = RUNTIME[t]
            if t == 0o52644 and len(hist) >= 3:
                ma = re.match(r'MOV #([0-7]+),-\(SP\)', hist[-3])
                ml = re.match(r'MOV #([0-7]+),-\(SP\)', hist[-2])
                if ma and ml:
                    sa, sl = int(ma.group(1), 8), int(ml.group(1), 8)
                    note += ' "%s"' % koi(img.d[sa:sa + sl])
            if t == 0o52224 and len(hist) >= 2:
                mc = re.match(r'MOV #([0-7]+),-\(SP\)', hist[-2])
                if mc:
                    note += ' %s' % chname(int(mc.group(1), 8))
        def rename(mm):
            off = int(mm.group(1), 8)
            return names.get(off, 'g%o' % off) + mm.group(2)
        shown = re.sub(r'(?<![#0-7])([0-7]+)\(R5\)(\)?)', rename, txt)
        raw = ' '.join('%06o' % img.w(a + i) for i in range(0, min(ln, 6), 2))
        print('%06o %-20s %-9s %-34s %s' % (a, raw, lab, shown, ('; ' + note) if note else ''))
        hist.append(txt)
        prev = a + ln


if __name__ == '__main__':
    main()
