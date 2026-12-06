#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""fulldis.py SAV OUT - the whole of a DECUS C program's code: stalk/tools/disasm/pdp11dis.py run again and again,
each time from the cases of the switches it found (DECUS C's sparse ones - a table of values, 177777, then the
addresses, read by MOV #T,R1 / CMP R0,(R1)+ - and the dense JMP @T(R0) after a CMP R0,#n) till no new case turns
up. What is left in gaps is data.
    python3 jj/tools/fulldis.py jj/tools/JJ.SAV jj.dis
"""
import os, re, subprocess, sys
DIS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'stalk', 'tools', 'disasm', 'pdp11dis.py')
sav, out = sys.argv[1], sys.argv[2]
d = open(sav, 'rb').read()
w = lambda a: d[a] | d[a + 1] << 8
starts = set()
while True:
    txt = subprocess.run(['python3', '-I', DIS, sav] +
                         ['%o' % s for s in sorted(starts)], capture_output=True, text=True).stdout
    lines = txt.split('\n')
    new = set()
    for i, l in enumerate(lines):
        m = re.search(r'MOV #(\d+),R1$', l)
        if m and i + 1 < len(lines) and 'CMP R0,(R1)+' in lines[i + 1]:
            t = int(m.group(1), 8); k = 0
            while w(t + 2 * k) != 0o177777: k += 1
            for j in range(k + 1): new.add(w(t + 2 * (k + 1 + j)))
        m = re.search(r'JMP @(\d+)\(R0\)', l)
        if m:
            t = int(m.group(1), 8); n = None
            for b in range(i - 1, max(0, i - 6), -1):
                mm = re.search(r'CMP R0,#(\d+)', lines[b])
                if mm: n = int(mm.group(1), 8); break
            if n is not None:
                for j in range(n + 1): new.add(w(t + 2 * j))
    new -= starts
    new = {a for a in new if 0o1000 <= a < len(d)}
    if not new: break
    starts |= new
open(out, 'w').write(txt)
print(len(starts), 'targets;', txt.count('gap'), 'gaps')
