#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""kalahorig.py - runs the original KALAH.SAV (games.dsk) in rt11play's PDP-11 with a script of lines,
and records the screen at every line it waits for, before every move and at the end of every game.

As a module: run(lines, games=None, sav=SAV) -> Run with .shots: a list of (kind, screen, instructions),
kind 'line' (the program waits for a line), 'move' (before a move: the board after the last one),
'end' (a game is over: the last board, before the pause); instructions - executed so far.
Stops when it waits for a line and the script has none, or after `games` games.

    python3 kalahorig.py 'Ч' 'М' '2' 'A' 3 4 ...     prints the shots
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(HERE, '..', '..', 'stalk', 'tools'))   # rt11play.py
import rt11play as R
import pyte

SAV = os.environ.get('KALAH_SAV', os.path.join(HERE, 'KALAH.SAV'))   # fetch.sh puts it here
MOVE_PC = 0o12566           # the main loop: before a side moves
END_PC = 0o12652            # the game is over: the pause before the next one
LINE_PC = 0o20706           # .TTYIN of the line the Pascal runtime reads, BCS .-2 after it


class Term(R.Terminal):
    def __init__(self):
        self.latin, self.n2_keys = False, True
        self.keys, self.raw_in, self.ctrl_c = [], b'', 0
        self.so, self.esc, self.row = False, 0, 0
        self.char_time, self.line_free, self.pending = 0.0, 0.0, []
        self.log = None
        self.line, self.line_ready = [], []
        self.screen = pyte.Screen(80, 24)
        self.stream = pyte.Stream(self.screen)
        self.raw = bytearray()

    def poll(self):
        pass

    def put(self, b):
        self.raw.append(b)
        s = self.translate(b & 0x7f)
        if s:
            self.stream.feed(s)

    def busy(self):
        return 0

    def flush(self, force=False):
        pass

    def close(self):
        pass

    def text(self):
        return [l.rstrip() for l in self.screen.display]


class Stop(Exception):
    pass


class Machine(R.Machine):
    def __init__(self, lines, games, sav):
        self.term = Term()
        super().__init__(open(sav, 'rb').read(), self.term, 0)
        self.lines = list(lines)
        self.games = games
        self.ended = 0
        self.shots = []
        self.steps = 0

    def shot(self, kind):
        self.shots.append((kind, self.term.text(), self.steps))

    def step(self):
        pc = self.r[7]
        self.steps += 1
        if pc == MOVE_PC:
            self.shot('move')
        elif pc == END_PC:
            self.shot('end')
            self.ended += 1
            if self.games is not None and self.ended >= self.games:
                raise Stop()
        elif pc == LINE_PC and not self.term.line_ready and self.rw(pc + 2) == 0o103776:
            self.shot('line')
            if not self.lines:
                raise Stop()
            for k in key_codes(self.lines.pop(0)) + [0o15]:
                self.term.keys.append(k)
        super().step()


def key_codes(text):
    """as the KOI-7 N2 keyboard sent them: Latin letters as capitals, Cyrillic letters as the codes 140-176"""
    cyr = 'ЮАБЦДЕФГХИЙКЛМНОПЯРСТУЖВЬЫЗШЭЩЧЪ'
    out = []
    for ch in text:
        u = ch.upper()
        if u in cyr:
            out.append(0o140 + cyr.index(u))
        elif 'a' <= ch <= 'z':
            out.append(ord(u))
        else:
            out.append(ord(ch))
    return out


class Run:
    pass


def run(lines, games=None, sav=SAV, limit=2_000_000_000):
    m = Machine(lines, games, sav)
    try:
        for _ in range(limit):
            m.step()
    except (Stop, R.Halt):
        pass
    res = Run()
    res.shots = m.shots
    res.raw = bytes(m.term.raw)
    return res


if __name__ == '__main__':
    r = run(sys.argv[1:])
    for kind, screen, n in r.shots:
        print('=' * 30, kind, n)
        while screen and not screen[-1]:
            screen = screen[:-1]
        print('\n'.join(screen))
