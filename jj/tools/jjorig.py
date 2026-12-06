#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""jjorig.py - runs the original JJ.SAV in rt11play's PDP-11 on a script, the way jj.sh's test mode runs (JJ_TEST=1,
see the top of jj.sh): no clock (the program has none), the keyboard from the script, the output as the VT52 got
it, with \\037 at every look at the keyboard that finds nothing waiting... (see below).

As a module: run(script) -> bytes. As a program: jjorig.py < script > output.
Script lines: "t i c" the character the i-th look at the keyboard (.TTYIN without waiting) finds, "k c" a character
for the next .TTYIN that waits (the name, the question after a game), "H b0 ... b483" jjack.dat's bytes (none: a
file of zeros - with no file at all the original clears 440 bytes at an address it never set, here 0, the vectors
and the JSW), "e i" stop at the i-th look. Every look is marked \\037 in the output; waits past the script's last
"k" stop the run. run() also gives the stray arguments rand() took (see jj.sh) and jjack.dat as it was left. The
file is a record of DECUS C's fput(): its length (a word, 484), then the table.
"""
import os, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(HERE, '..', '..', 'stalk', 'tools'))   # rt11play.py
import rt11play as R

SAV = os.environ.get('JJ_SAV', os.path.join(HERE, 'JJ.SAV'))   # fetch.sh puts it here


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
    def __init__(self, script, files):
        self.term = Term()
        super().__init__(open(SAV, 'rb').read(), self.term, 0, files=files)
        self.looks, self.stop_at, self.t, self.k = 0, -1, {}, []
        self.trace = None                    # a list: (instructions, output length) at every look, if wanted
        self.strays = []
        self.player, self.played = None, []  # player(machine) -> a key or None, at a look; played: its lines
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

    def step(self):
        self.count += 1                      # instructions, for the timing (jj.sh's cost of a frame)
        if self.r[7] == 0o24442:             # rand(): its argument, the caller's stray stack slot
            self.strays.append(self.rw(self.r[5] + 4))
        super().step()

    def emt(self, code):
        r = self.r
        if code == 0o340:                    # .TTYIN
            if self.rw(r[7]) == 0o103776:    # BCS .-2: one that waits
                if not self.k:
                    raise Stop()
                r[0], self.c = self.k.pop(0), 0
                return
            self.looks += 1
            self.term.out.append(0o37)
            if self.trace is not None:
                self.trace.append((self.count, len(self.term.out)))
            if 0 <= self.stop_at < self.looks:
                raise Stop()
            if self.looks not in self.t and self.player:
                k = self.player(self)
                if k is not None:
                    self.t[self.looks] = k
                    self.played.append('t %d %d' % (self.looks, k))
            if self.looks in self.t:
                r[0], self.c = self.t[self.looks], 0
            else:
                self.c = 1
                self.count += 111            # RT-11 V5.3 SJ's own code for an empty poll (see patrul/tools)
            return
        if code == 0o350:                    # .EXIT
            raise Stop()
        return super().emt(code)


def run(script, limit=2_000_000_000, trace=None, full=False, player=None):
    """the output; full: (the output, the strays, jjack.dat's bytes at the end, the "t" lines a player added)"""
    lines = script.splitlines() if isinstance(script, str) else list(script)
    files = tempfile.mkdtemp(prefix='jjorig-')
    hof = b''                                # jjack.dat: DECUS C's fput record - its length, then the bytes
    for line in lines:
        if line.startswith('H '):
            hof = bytes(int(x) for x in line[2:].split())
    rec = len(hof).to_bytes(2, 'little') + hof
    open(os.path.join(files, 'JJACK.DAT'), 'wb').write(rec + bytes(512 - len(rec)))
    m = Machine(lines, files)
    m.trace, m.player = trace, player
    try:
        for _ in range(limit):
            m.step()
    except (Stop, R.Halt):
        pass
    if full:
        d = open(os.path.join(files, 'JJACK.DAT'), 'rb').read()
        n = int.from_bytes(d[:2], 'little') if len(d) >= 2 else 0
        return bytes(m.term.out), m.strays, d[2:2 + n], m.played
    return bytes(m.term.out)


if __name__ == '__main__':
    sys.stdout.buffer.write(run(sys.stdin.read()))
