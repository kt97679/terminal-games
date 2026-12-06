#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""stadoorig.py - runs the original STADO.SAV in rt11play's PDP-11 on a script, the way stado.sh's test mode runs
(STADO_TEST=1, see the top of stado.sh): the keyboard from the script, the output as the terminal got it, with \\037
at every look at the keyboard (a .TTYIN that does not wait: the first question's), no time (the program has none:
the line paces it).

As a module: run(script) -> bytes. As a program: stadoorig.py < script > output.
Script lines: "t i c" the key (its code, as the KOI-7 keyboard sent it) typed at the i-th look; "k c" a key typed
when the runtime's .TTYIN, that waits, needs one (every read after the first question); "e i" stop at the i-th look.
run(full=True) also gives the keys a player (run(player=f): f(machine) at every read the script has no key for, a
key or None) typed, as "k" lines.

The keyboard is RT-11's: with the job status word's special mode off (STADO never sets it) the keys go into a line,
echoed and edited, that the program gets after Return (with CR LF): a look finds the line's next character, or
none. Small letters would come as capitals without TTLC$ in the job status word; STADO sets it.
"""
import os, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(HERE, '..', '..', 'stalk', 'tools'))   # rt11play.py
import rt11play as R

SAV = os.environ.get('STADO_SAV', os.path.join(HERE, 'STADO.SAV'))   # fetch.sh puts it here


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
        super().__init__(open(SAV, 'rb').read(), self.term, 0, sj=True, files=files)
        self.looks, self.stop_at, self.t, self.k = 0, -1, {}, []
        self.ring, self.lines = [], 0            # RT-11's keyboard ring, the line ends in it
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

    def emt(self, code):
        r = self.r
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
    files = tempfile.mkdtemp(prefix='stadoorig-')
    m = Machine(lines, files, player)
    try:
        for _ in range(limit):
            m.step()
    except (Stop, R.Halt):
        pass
    if full:
        return bytes(m.term.out), m.played
    return bytes(m.term.out)


if __name__ == '__main__':
    sys.stdout.buffer.write(run(sys.stdin.read()))
