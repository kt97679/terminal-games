#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Writes STALK.MEM: memory 0-060017 of STALK.SAV after its own unpacker has run
(the image the disassembly and stalkref.py use)."""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import rt11play as R


class Quiet:
    fout = 1
    def ready(self): return False
    def getkey(self): return None
    def getline_char(self): return None
    def put(self, b): pass
    def busy(self): return -1
    def flush(self, force=False): pass


m = R.Machine(open(os.path.join(HERE, 'STALK.SAV'), 'rb').read(), Quiet(), 0)
while m.r[7] != 0o51250:
    m.step()
open(os.path.join(HERE, 'STALK.MEM'), 'wb').write(bytes(m.mem[:0o60020]))
print('STALK.MEM written')
