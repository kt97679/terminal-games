#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""How long the original takes, at the emulator's 500000 instructions a second, from the
Enter after the number to each message of the dungeon generation and to the level screen."""
import sys, time
import os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rt11play as R
R5 = 0o60016

class Stub:
    fout = 1
    def __init__(self, number):
        self.keys, self.out, self.marks = [], bytearray(), []
        self.number = number
    def ready(self): return bool(self.keys)
    def getkey(self): return self.keys.pop(0) if self.keys else None
    def getline_char(self): return self.getkey()
    def put(self, b): self.out.append(b & 0x7f); self.marks.append(self.m.count_now())
    def busy(self): return -1
    def flush(self, force=False): pass

def run(number, count, game=1):
    st = Stub(number)
    m = R.Machine(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'STALK.SAV'), 'rb').read(), st, 0)
    n = [0]
    m.count_now = lambda: n[0]
    st.m = m
    while m.r[7] != 0o6566:      # the count loop (keys typed before it are thrown away)
        m.step()
    st.keys = list(b'7')
    while m.r[7] != 0o6622:
        m.step()
    m.mem[R5 + 0o44], m.mem[R5 + 0o45] = count & 0xff, count >> 8
    st.keys = list(number.encode() + b'\r\n')
    while m.r[7] != 0o6650:      # the number has been read
        m.step()
    st.out.clear(); st.marks.clear()
    while m.r[7] != 0o20544:     # the first command
        m.step(); n[0] += 1
    out = bytes(st.out)
    def at(s):
        i = out.find(s)
        return st.marks[i] / 500000
    return {'hint': at(b'dlq'), 'corridor': at(b'temnyj'), 'skeletons': at(b's k e'), 'aaa': at(b'a-a-a'),
            'screen': at(b'podzemelxe'), 'first command': n[0] / 500000}

for number, count in (('42', 7), ('1986', 1200), ('0', 0), ('-5', 2500), ('777', 99)):
    r = run(number, count)
    print(number, count, '  '.join('%s %.2f' % kv for kv in r.items()))
