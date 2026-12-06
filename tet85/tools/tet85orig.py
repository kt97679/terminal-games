#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""tet85orig.py - runs the original TET85.SAV in rt11play's PDP-11 on a script, the way tet85.sh's test mode runs
(TET85_TEST=1, see the top of tet85.sh): the keyboard from the script, the output as the VT52 got it, with \\037 at
every look at the keyboard (a .TTYIN that does not wait), no time - the program's two timing routines are taken
out: its measure of the line (20202) gives 347, its wait (20302) returns at once.

As a module: run(script) -> bytes. As a program: tet85orig.py < script > output.
Script lines: "t i c" the key (its code) typed at the i-th look; "k c" a key typed when a .TTYIN that waits (the
runtime's reads: the name, the answer) needs one; "D b0 ... b399" TET.DAT's 400 bytes; "e i" stop at the i-th look.
run(full=True) also gives TET.DAT as it was left and the keys a player (run(player=f): f(machine) at every look
the script has no key for, a key or None) typed, as "t" lines.

The keyboard is RT-11's: small letters come as capitals (the job status word has no TTLC$), and with the job status
word's special mode off (the runtime's reads turn it off, and nothing turns it on before the next game's level
question) the keys go into a line, echoed and edited, that the program gets after Return (with CR LF): a look then
finds the line's next character, or none. Keys typed and not read yet wait in RT-11's ring, in either mode.
"""
import os, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(HERE, '..', '..', 'stalk', 'tools'))   # rt11play.py
import rt11play as R

SAV = os.environ.get('TET85_SAV', os.path.join(HERE, 'TET85.SAV'))   # fetch.sh puts it here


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

    def step(self):
        r = self.r
        if r[7] == 0o20202:                  # the measure of the line: 347 loops a character (4800 baud, a DVK)
            self.ww(self.rw(r[6] + 2), 347)
            r[7] = self.rw(r[6])
            r[6] = (r[6] + 4) & 0xffff
            return
        if r[7] == 0o20302:                  # the wait: none
            r[7] = self.rw(r[6])
            r[6] = (r[6] + 6) & 0xffff
            return
        super().step()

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
            if self.rw(r[7]) == 0o103776:    # BCS .-2: the runtime's, that waits
                while True:
                    k = self.take(special)
                    if k is not None:
                        break
                    if not self.k:
                        raise Stop()
                    self.typed(upper(self.k.pop(0)), special)
                r[0], self.c = k, 0
                return
            self.looks += 1
            self.term.out.append(0o37)
            if 0 <= self.stop_at < self.looks:
                raise Stop()
            if self.looks not in self.t and self.player:
                k = self.player(self)
                if k is not None:
                    self.t[self.looks] = k
                    self.played.append('t %d %d' % (self.looks, k))
            if self.looks in self.t:
                self.typed(upper(self.t[self.looks]), special)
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
    files = tempfile.mkdtemp(prefix='tet85orig-')
    for line in lines:
        if line.startswith('D '):
            open(os.path.join(files, 'TET.DAT'), 'wb').write(bytes(int(x) for x in line[2:].split()) + bytes(112))
    m = Machine(lines, files, player)
    try:
        for _ in range(limit):
            m.step()
    except (Stop, R.Halt):
        pass
    if full:
        p = os.path.join(files, 'TET.DAT')
        return bytes(m.term.out), (open(p, 'rb').read()[:400] if os.path.exists(p) else None), m.played
    return bytes(m.term.out)


if __name__ == '__main__':
    sys.stdout.buffer.write(run(sys.stdin.read()))
