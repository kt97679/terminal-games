#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""spcorig.py - runs the original SPCINV.SAV in rt11play's PDP-11 on a script, the way spcinv.sh's test mode
runs (SPCINV_TEST=1, see the top of spcinv.sh): the clock (.GTIM) one tick later at every reading, so every pass
of the program's loop is a tick; the keyboard from the script; the output as the VT52 got it, with \\037 at every
reading of the clock.

As a module: run(script) -> bytes. As a program: spcorig.py < script > output.
Script lines: "C n" the clock's first reading, "P n" the highest score (SPCINV.DAT), "k c" a character for the
next .TTYIN (one that waits), "t i c" the character .TTINR gives before the i-th reading of the clock, "e i" stop
at the i-th reading. A .TTYIN takes the next "k" line, dropping the "t" ones before it; .TTINR looks at the first
"t" line left (past the "k" ones), dropping it if its time has gone.
"""
import os, sys, tempfile, struct
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(HERE, '..', '..', 'stalk', 'tools'))   # rt11play.py
import rt11play as R

SAV = os.environ.get('SPCINV_SAV', os.path.join(HERE, 'SPCINV.SAV'))   # fetch.sh puts it here


class Stop(Exception):
    pass


class Term:
    def __init__(self):
        self.out = bytearray()
        self.keys = []
        self.screen = None                   # a pyte screen of what it shows, for a player (bot.py)

    def put(self, b):
        self.out.append(b & 0x7f)
        if self.screen is not None:
            s = self.vt.translate(b & 0x7f)
            if s:
                self.stream.feed(s)

    def watch(self):
        import pyte
        self.screen = pyte.Screen(80, 24)
        self.stream = pyte.Stream(self.screen)
        self.vt = R.Terminal.__new__(R.Terminal)
        self.vt.esc, self.vt.so, self.vt.row, self.vt.latin, self.vt.koi8 = 0, False, 0, True, False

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
        self.player, self.played = player, []   # player(machine) -> a key or None; played: its script lines
        if player:
            self.term.watch()
        super().__init__(open(SAV, 'rb').read(), self.term, 0, files=files)
        self.ticks, self.stop_at, self.items, self.gtims, self.p = 0, -1, [], 0, 0
        for line in script:
            w = line.split()
            if not w:
                continue
            if w[0] == 'C':
                self.ticks = int(w[1])
            elif w[0] == 'e':
                self.stop_at = int(w[1])
            elif w[0] in 'kt':
                self.items.append(w)

    def emt(self, code):
        r = self.r
        if code == 0o340:                    # .TTYIN, .TTINR
            waits = self.rw(r[7]) == 0o103776  # BCS .-2: the .TTYIN macro's loop
            items = self.items
            while self.p < len(items) and items[self.p] is None:
                self.p += 1
            if waits:                        # "t" lines before its "k" dropped
                while self.p < len(items) and (items[self.p] is None or items[self.p][0] == 't'):
                    self.p += 1
                if self.p == len(items) and self.player:
                    k = self.player(self, True)
                    if k is not None:
                        self.played.append('k %d' % k)
                        r[0], self.c = k, 0
                        return
                if self.p == len(items):
                    raise Stop()
                r[0], self.c = int(items[self.p][1]), 0
                items[self.p] = None
                return
            it, j = None, self.p                 # the first "t" line left, past the "k" ones
            while j < len(items):
                w = items[j]
                if w is not None and w[0] == 't':
                    if int(w[1]) > self.gtims:
                        it = w
                        break
                    items[j] = None              # too late: dropped
                j += 1
            if it is None and self.player:
                k = self.player(self, False)
                if k is not None:
                    self.played.append('t %d %d' % (self.gtims + 1, k))
                    r[0], self.c = k, 0
                else:
                    self.c = 1
                return
            if it and int(it[1]) == self.gtims + 1:
                items[j] = None
                r[0], self.c = int(it[2]), 0
            else:
                self.c = 1
            return
        if code == 0o350:                    # .EXIT
            raise Stop()
        if code == 0o375 and self.rb(r[0] + 1) == 0o21:   # .GTIM
            self.gtims += 1
            self.term.out.append(0o37)
            if 0 <= self.stop_at < self.gtims:
                raise Stop()
            t = self.ticks + self.gtims - 1
            buf = self.rw(r[0] + 2)
            self.ww(buf, (t >> 16) & 0xffff)
            self.ww(buf + 2, t & 0xffff)
            self.c = 0
            return
        return super().emt(code)


def run(script, limit=2_000_000_000, player=None):
    """the output; with a player, (the output, the script it played)"""
    lines = script.splitlines() if isinstance(script, str) else list(script)
    files = tempfile.mkdtemp(prefix='spcorig-')
    for line in lines:
        if line.startswith('P '):                  # the highest score: SPCINV.DAT's first word
            open(os.path.join(files, 'SPCINV.DAT'), 'wb').write(struct.pack('<H', int(line[2:])) + bytes(510))
    m = Machine(lines, files, player)
    try:
        for _ in range(limit):
            m.step()
    except (Stop, R.Halt):
        pass
    if player:
        head = [l for l in lines if l.split() and l.split()[0] in 'CPk']
        tail = [l for l in lines if l.startswith('e ')]
        return bytes(m.term.out), '\n'.join(head + m.played + tail) + '\n'
    return bytes(m.term.out)


if __name__ == '__main__':
    sys.stdout.buffer.write(run(sys.stdin.read()))
