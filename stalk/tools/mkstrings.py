#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Writes strings.json: every string the game writes (address, length) from the listing."""
import json, os, re
HERE = os.path.dirname(os.path.abspath(__file__))
d = open(os.path.join(HERE, 'STALK.MEM'), 'rb').read()
lines = open(os.path.join(HERE, 'disasm', 'stalk-full.dis')).read().split('\n')
def norm(b):
    out = []
    for c in b:
        c &= 0x7f
        if c == 13: continue
        if c in (9, 10, 27): out.append(chr(c))
        elif c < 32: out.append('·')
        elif c >= 0x60: out.append(bytes([c | 0x80]).decode('koi8-r'))
        else: out.append(chr(c))
    return ''.join(out)
tab = {}
for i, l in enumerate(lines):
    if 'JSR PC,52644' in l:
        a = re.search(r'MOV #([0-7]+),-\(SP\)', lines[i - 3]); n = re.search(r'MOV #([0-7]+),-\(SP\)', lines[i - 2])
        if a and n:
            a, n = int(a.group(1), 8), int(n.group(1), 8)
            tab.setdefault(norm(d[a:a + n]), [a, n])
json.dump(tab, open(os.path.join(HERE, 'strings.json'), 'w'), ensure_ascii=False, indent=0)
print(len(tab))
for k in tab:
    if len(k) < 60: print(repr(k))
