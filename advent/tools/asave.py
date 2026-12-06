#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""asave.py - ADVENT's saved game (ASAVE.DAT; AINDX.DAT is one too): the COMMON in 13 unformatted records, as RT-11
FORTRAN IV writes them - 256-word blocks of the records' words, at a block's end the byte offsets where records end
in it (from word 254 down) and their count (word 255; 0100000 in the last block). The runtime does not clear its
buffer between blocks: the last block ends with the block before's words.

As a module: read(bytes) -> records (lists of words), write(records) -> bytes, State (the variables by Woods' names,
the objects moved as the program moves them). As a program: asave.py FILE - the variables.
"""
import struct, sys

# the records' variables, as SAVEGM writes them: NAME a word, NAME:N an array, @ LOGICAL*4 (a word and a zero)
LAYOUT = ['STAMP1 STAMP2 STAMP3',
          'RTEXT:205 KTAB:300 ATAB1:300 ATAB2:300',
          'ATLOC:150 LINK:200 PLACE:100 FIXED:100 HOLDNG',
          'PTEXT:100 ABB:150 W42532 W42534 CLSSES',
          'OLDLOC LOC CVAL:12 NEWLOC KEY:150',
          'PLAC:100 FIXD:100 ACTSPK:35 COND:150 HINTS:80',
          'HNTMAX PROP:100 TALLY TALLY2 HINTLC:20',
          'CHLOC CHLOC2 DSEEN:6@ DFLAG DLOC:6 DALTLC',
          'TURNS LMWARN@ KNFLOC DETAIL ABBNUM',
          'NUMDIE MAXDIE DKILL FOOBAR BONUS',
          'CLOCK1 CLOCK2 CLOSNG@ PANIC@ CLOSED@',
          'GAVEUP@ SCORNG@ ODLOC:6 CTEXT:12 STEXT:150 LTEXT:150',
          'TRAVV:750 TRAVC:750 TRAVD:750 MAXTRS HINTED:20@ W60264']


def read(data):
    recs, cur = [], []
    for b in range(len(data) // 512):
        w = list(struct.unpack_from('<256H', data, 512 * b))
        n = w[255] & 0x7fff
        pos = 0
        for i in range(n):
            e = w[254 - i] // 2
            cur += w[pos:e]
            recs.append(cur)
            cur, pos = [], e
        cur += w[pos:255 - n]
        if w[255] & 0x8000:
            break
    return recs


def write(recs):
    out, buf, n, ends = [], [0] * 256, 0, []

    def flush(last=False):
        for i, e in enumerate(ends):
            buf[254 - i] = 2 * e
        buf[255] = len(ends) | (0x8000 if last else 0)
        out.append(struct.pack('<256H', *buf))
    for r in recs:
        for w in r:
            if n >= 255 - len(ends):
                flush()
                n, ends = 0, []
            buf[n] = w & 0xffff
            n += 1
        if n > 254 - len(ends):
            flush()
            n, ends = 0, []
        ends.append(n)
    flush(True)
    return b''.join(out)


def items(rec):
    for item in LAYOUT[rec].split():
        name, l = item.rstrip('@'), item.endswith('@')
        name, n = (name.split(':')[0], int(name.split(':')[1])) if ':' in name else (name, 0)
        yield name, n, l


class State:
    """the variables (arrays 1-based, signed words) of a saved game"""
    def __init__(self, data):
        self.v = {}
        for r, words in enumerate(read(data)):
            p = 0
            for name, n, l in items(r):
                get = lambda: (lambda x: x - 65536 if x > 32767 else x)(words[p])
                if n:
                    a = [0]
                    for _ in range(n):
                        a.append(get())
                        p += 1 + l
                    self.v[name] = a
                else:
                    self.v[name] = get()
                    p += 1 + l

    def __getitem__(self, k):
        return self.v[k]

    def __setitem__(self, k, x):
        self.v[k] = x

    def bytes(self):
        recs = []
        for r in range(len(LAYOUT)):
            w = []
            for name, n, l in items(r):
                for x in (self.v[name][1:] if n else [self.v[name]]):
                    w.append(x & 0xffff)
                    if l:
                        w.append(0)
            recs.append(w)
        return write(recs)

    # the objects' lists, as the program keeps them (CARRY, DROP, MOVE)
    def place(self, o):
        return self.v['PLACE'][o] if o <= 100 else self.v['FIXED'][o - 100]

    def carry(self, o, where):
        v = self.v
        if o <= 100:
            if v['PLACE'][o] == -1:
                return
            v['PLACE'][o] = -1
            v['HOLDNG'] += 1
        if v['ATLOC'][where] == o:
            v['ATLOC'][where] = v['LINK'][o]
            return
        t = v['ATLOC'][where]
        while v['LINK'][t] != o:
            t = v['LINK'][t]
        v['LINK'][t] = v['LINK'][o]

    def drop(self, o, where):
        v = self.v
        if o <= 100:
            if v['PLACE'][o] == -1:
                v['HOLDNG'] -= 1
            v['PLACE'][o] = where
        else:
            v['FIXED'][o - 100] = where
        if where <= 0:
            return
        v['LINK'][o] = v['ATLOC'][where]
        v['ATLOC'][where] = o

    def move(self, o, where):
        f = self.place(o)
        if 0 < f <= 300:
            self.carry(o, f)
        self.drop(o, where)

    def take(self, o):
        """the object carried (from wherever it was)"""
        self.move(o, self.v['LOC'])
        self.carry(o, self.v['LOC'])


if __name__ == '__main__':
    s = State(open(sys.argv[1], 'rb').read())
    for k, x in s.v.items():
        print(k, x if not isinstance(x, list) else ' '.join(map(str, x[1:])))
