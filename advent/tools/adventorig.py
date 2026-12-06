#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""adventorig.py - runs the original ADVENT.SAV (with its AINDX.DAT and ATEXT.DAT) in rt11play's PDP-11 (with the
FP11 its FORTRAN IV code needs) on a script, the way advent.sh's test mode runs (ADVENT_TEST=1, see the top of
advent.sh): the lines typed from the script, the output as the terminal got it, no time. The program's random
numbers come from the date (IDATE): the script gives it.

As a module: run(script) -> bytes. As a program: adventorig.py < script > output.
Script lines: "k c" a key typed when the program reads the terminal (the keys make lines, echoed and edited by
RT-11's line mode); "d m d y" the date (month, day, year - 1900); "s b0 b1 ..." ASAVE.DAT's bytes, if there is one.
run(full=True) also gives ASAVE.DAT as the program left it, and the keys a player (run(player=f): f(machine) when
a read finds no key, a key or None) typed, as "k" lines.
"""
import os, shutil, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(HERE, '..', '..', 'stalk', 'tools'))   # rt11play.py
import rt11play as R

SAV = os.environ.get('ADVENT_SAV', os.path.join(HERE, 'ADVENT.SAV'))   # fetch.sh puts these here
DATA = ('AINDX.DAT', 'ATEXT.DAT')


class Stop(Exception):
    pass


class Term:
    def __init__(self):
        self.out = bytearray()

    def put(self, b):
        self.out.append(b & 0x7f)

    def ready(self):
        return False

    def getkey(self):
        return None

    def getline_char(self):
        return None

    def busy(self):
        return 0

    def flush(self, force=False):
        pass

    def close(self):
        pass

    def poll(self):
        pass


class Machine(R.Machine):
    def __init__(self, script, files, player=None):
        self.term = Term()
        self.player, self.played = player, []
        super().__init__(open(SAV, 'rb').read(), self.term, 0, sj=True, files=files, fpu=True)
        self.looks, self.stop_at, self.t, self.k = 0, -1, {}, []
        self.ring, self.lines = [], 0            # RT-11's keyboard ring, the line ends in it
        self.date = (1, 1, 94)
        for line in script:
            w = line.split()
            if not w:
                continue
            if w[0] == 'e':
                self.stop_at = int(w[1])
            elif w[0] == 't':
                self.t[int(w[1])] = int(w[2])
            elif w[0] == 'k':
                self.k.append(int(w[1]))
            elif w[0] == 'd':
                self.date = tuple(int(x) for x in w[1:4])

    def typed(self, k, special):             # a key typed: into RT-11's ring (line mode: echoed, edited)
        ring, out = self.ring, self.term.out
        if special:
            ring.append(k)
            if k == 0o12:
                self.lines += 1
            return
        tail = len(ring) - 1 - max((i for i, c in enumerate(ring) if c == 0o12), default=-1)   # this line's
        if k in (0o15, 0o12):
            ring += [0o15, 0o12]
            self.lines += 1
            out += b'\r\n'
        elif k in (0o177, 0o10):
            if tail:
                ring.pop()
                out += b'\b \b'
        elif k == 0o25:                      # ctrl-U: the line away
            del ring[len(ring) - tail:]
            out += b'^U\r\n'
        elif k >= 0o40:
            ring.append(k)
            out.append(k)

    def take(self, special):                 # what .TTYIN gets from the ring, None if nothing
        if not self.ring or not special and not self.lines:
            return None
        k = self.ring.pop(0)
        if k == 0o12:
            self.lines -= 1
        return k

    def transfer_ch(self, ch, block, buf, wcnt, write):
        kind, f = self.chan.get(ch, (None, None))
        if kind != 'tt' or write:
            return super().transfer_ch(ch, block, buf, wcnt, write)
        n = 0                                # a line, as the TT handler gives it: till LF or the buffer is full
        while n < 2 * wcnt:
            k = self.take(False)
            if k is None:
                if not self.k and self.player:
                    c = self.player(self)
                    if c is not None:
                        self.k.append(c)
                        self.played.append('k %d' % c)
                if not self.k:
                    raise Stop()
                self.typed(self.k.pop(0), False)
                continue
            self.wb(buf + n, k)
            n += 1
            if k == 0o12:
                break
        self.r[0] = (n + 1) // 2
        self.c = 0

    def emt(self, code):
        r = self.r
        if code == 0o374 and r[0] >> 8 == 0o12:       # .DATE: the script's
            m, d, y = self.date
            r[0] = (((y - 72) >> 5) & 3) << 14 | m << 10 | d << 5 | (y - 72) & 31
            self.c = 0
            return
        if code == 0o340:                    # .TTYIN
            special = bool(self.rw(0o44) & 0o10000)
            up = (lambda k: k) if self.rw(0o44) & 0o40000 else upper
            if self.rw(r[7]) == 0o103776:    # BCS .-2: the runtime's, that waits
                while True:
                    k = self.take(special)
                    if k is not None:
                        break
                    if not self.k and self.player:
                        c = self.player(self)
                        if c is not None:
                            self.k.append(c)
                            self.played.append('k %d' % c)
                    if not self.k:
                        raise Stop()
                    self.typed(up(self.k.pop(0)), special)
                r[0], self.c = k, 0
                return
            self.looks += 1
            self.term.out.append(0o37)
            if 0 <= self.stop_at < self.looks:
                raise Stop()
            if self.looks in self.t:
                self.typed(up(self.t[self.looks]), special)
            k = self.take(special)
            if k is not None:
                r[0], self.c = k, 0
            else:
                self.c = 1
            return
        if code == 0o350:                    # .EXIT
            raise Stop()
        return super().emt(code)


def upper(k):
    return k - 32 if 0o141 <= k <= 0o172 else k


def run(script, limit=3_000_000_000, full=False, player=None):
    lines = script.splitlines() if isinstance(script, str) else list(script)
    files = tempfile.mkdtemp(prefix='adventorig-')
    for name in DATA:
        shutil.copy(os.path.join(os.path.dirname(SAV), name), files)
    for line in lines:
        if line.startswith('s '):
            open(os.path.join(files, 'ASAVE.DAT'), 'wb').write(bytes(int(x) for x in line[2:].split()))
    m = Machine(lines, files, player)
    try:
        for _ in range(limit):
            m.step()
    except (Stop, R.Halt):
        pass
    if full:
        p = os.path.join(files, 'ASAVE.DAT')
        return bytes(m.term.out), (open(p, 'rb').read() if os.path.exists(p) else None), m.played
    return bytes(m.term.out)


if __name__ == '__main__':
    sys.stdout.buffer.write(run(sys.stdin.read()))
