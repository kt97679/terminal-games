#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""pdp8.py - a PDP-8 (4K, no EAE) with its teletype, enough to run FOCAL, 1969 from its paper tape and LUNAR in it.

    import pdp8
    m = pdp8.PDP8(); m.load_bin(open('focal69.bin', 'rb').read()); m.pc = 0o200
    out = m.run(text_typed)      # the printout, as FOCAL types it

The memory reference instructions, the operate groups 1 and 2 (the 8/I's order: CLA CLL, CMA CML, IAC, the
rotates; skips, CLA, OSR, HLT), the interrupt system (ION after the next instruction), and the teletype: the
keyboard (KSF KCC KRS KRB, device 03) and the printer (TSF TCF TPC TLS, device 04), which takes 100 instructions to
type a character. Other IOTs do nothing (FOCAL tries many to find out what machine it is on). The typed text goes
in a character at a time when the keyboard is free, with the eighth bit set as a teletype sends it.
"""
import collections


class Halt(Exception):
    pass


class PDP8:
    def __init__(self):
        self.m = [0] * 4096
        self.ac = self.link = self.pc = 0
        self.sr = 0
        self.ion = False
        self.ion_next = False
        self.kflag = False
        self.kbuf = 0
        self.tflag = False
        self.tbusy = 0
        self.out = []
        self.typed = collections.deque()
        self.gap = 0
        self.pace = 300                           # instructions between typed characters
        self.count = 0
        self.unknown = collections.Counter()

    def load_bin(self, tape):
        """a BIN-format paper tape: leader, origins and words, the last word the checksum, trailer"""
        frames = [b for b in tape]
        i = 0
        while i < len(frames) and frames[i] == 0o200:
            i += 1
        addr, words, total, last = 0, [], 0, None
        while i < len(frames):
            f = frames[i]
            if f == 0o200:
                break
            if f & 0o300 == 0o300:                    # a field setting: one frame, not in the checksum
                i += 1
                continue
            w = ((f & 0o77) << 6) | (frames[i + 1] & 0o77)
            if last is not None:
                kind, a, v = last
                if kind == 'data':
                    self.m[a] = v
            if f & 0o100:
                addr = w
                last = ('origin', addr, w)
            else:
                last = ('data', addr, w)
                addr = (addr + 1) & 0o7777
            total += (f & 0o377) + (frames[i + 1] & 0o377)
            i += 2
        if last is None or last[0] != 'data':
            raise ValueError('no checksum')
        f1, f2 = (last[2] >> 6), last[2] & 0o77
        total -= f1 + f2
        if total & 0o7777 != last[2]:
            raise ValueError('checksum %o, not %o' % (total & 0o7777, last[2]))

    def ea(self, ins):
        a = ins & 0o177
        if ins & 0o200:
            a |= (self.pc - 1) & 0o7600
        if ins & 0o400:
            if 0o10 <= a <= 0o17:
                self.m[a] = (self.m[a] + 1) & 0o7777
            a = self.m[a]
        return a

    def step(self):
        m = self.m
        if self.ion and (self.kflag or self.tflag):
            m[0] = self.pc
            self.pc = 1
            self.ion = self.ion_next = False
        if self.ion_next:
            self.ion, self.ion_next = True, False
        ins = m[self.pc]
        self.pc = (self.pc + 1) & 0o7777
        op = ins >> 9
        self.count += 1
        if self.tbusy:
            self.tbusy -= 1
            if not self.tbusy:
                self.tflag = True
        if not self.kflag and self.typed:
            if self.gap:
                self.gap -= 1
            else:
                self.kbuf = self.typed.popleft() | 0o200
                self.kflag = True
                self.gap = self.pace
        if op < 6:
            a = self.ea(ins)
            if op == 0:
                self.ac &= m[a]
            elif op == 1:
                s = self.ac + m[a]
                if s > 0o7777:
                    self.link ^= 1
                self.ac = s & 0o7777
            elif op == 2:
                m[a] = (m[a] + 1) & 0o7777
                if not m[a]:
                    self.pc = (self.pc + 1) & 0o7777
            elif op == 3:
                m[a] = self.ac
                self.ac = 0
            elif op == 4:
                m[a] = self.pc
                self.pc = (a + 1) & 0o7777
            else:
                self.pc = a
        elif op == 6:
            self.iot(ins)
        else:
            self.opr(ins)

    def iot(self, ins):
        dev, fn = (ins >> 3) & 0o77, ins & 7
        if dev == 0:
            if fn == 1:
                self.ion_next = True
            elif fn == 2:
                self.ion = self.ion_next = False
            else:
                self.unknown[ins] += 1
        elif dev == 3:
            if fn & 1 and self.kflag:
                self.pc = (self.pc + 1) & 0o7777
            if fn & 2:
                self.ac = 0
                self.kflag = False
            if fn & 4:
                self.ac |= self.kbuf
        elif dev == 4:
            if fn & 1 and self.tflag:
                self.pc = (self.pc + 1) & 0o7777
            if fn & 2:
                self.tflag = False
            if fn & 4:
                self.out.append(self.ac & 0o177)
                self.tbusy = 100
        else:
            self.unknown[ins] += 1

    def opr(self, ins):
        if not ins & 0o400:                       # group 1
            if ins & 0o200:
                self.ac = 0
            if ins & 0o100:
                self.link = 0
            if ins & 0o40:
                self.ac ^= 0o7777
            if ins & 0o20:
                self.link ^= 1
            if ins & 1:
                s = self.ac + 1
                if s > 0o7777:
                    self.link ^= 1
                self.ac = s & 0o7777
            r = (ins >> 1) & 7                     # RAR 4, RAL 2, twice 1
            if r & 6:
                n = 2 if r & 1 else 1
                v = (self.link << 12) | self.ac
                for _ in range(n):
                    if r & 4:
                        v = (v >> 1) | ((v & 1) << 12)
                    else:
                        v = ((v << 1) & 0o17777) | (v >> 12)
                self.link, self.ac = v >> 12, v & 0o7777
            elif r == 1:                          # BSW (8/E); not used by FOCAL
                self.ac = ((self.ac & 0o77) << 6) | (self.ac >> 6)
        elif not ins & 1:                         # group 2
            skip = False
            if ins & 0o100 and self.ac & 0o4000:
                skip = True
            if ins & 0o40 and self.ac == 0:
                skip = True
            if ins & 0o20 and self.link:
                skip = True
            if ins & 0o10:
                skip = not skip
            if skip:
                self.pc = (self.pc + 1) & 0o7777
            if ins & 0o200:
                self.ac = 0
            if ins & 4:
                self.ac |= self.sr
            if ins & 2:
                raise Halt()
        else:
            self.unknown[ins] += 1
            if ins & 0o200:
                self.ac = 0

    def run(self, typed='', until=None, limit=50000000, idle=200000):
        """type the text (a character whenever the keyboard is free), run until the text is all in and the printout
        ends with `until`, or nothing has been typed or printed for `idle` instructions; the printout"""
        self.typed.extend(ord(c) for c in typed)
        start = len(self.out)
        quiet = 0
        n0 = self.count
        while self.count - n0 < limit:
            before = len(self.out)
            self.step()
            if len(self.out) != before or self.typed or self.kflag:
                quiet = 0
            else:
                quiet += 1
            if until and not self.typed and not self.kflag and ''.join(map(chr, self.out[start:])).endswith(until):
                break
            if quiet > idle:
                break
        return ''.join(map(chr, self.out[start:]))
