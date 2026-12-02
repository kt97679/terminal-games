#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""kosorig.py - runs the original KOSMOS.SAV in rt11play's PDP-11 with the SJ monitor's keyboard call (it
never waits) and a script of keys, and records the screen at every loop of polling - each batch of the
main wait (its entry at 2040) and each poll of the phasers (30406) - at every key waited for and at the end.

As a module: run(script, frames=None) -> Run with .shots: a list of (kind, screen), kind 'F', 'K' or 'E'.
Script items:
  ('k', 'X')        a key, given when the program waits for one (the title, an arrow after Esc)
  ('s', n, '1')     the class key, given after n empty polls of the class prompt (n is the seed)
  ('f', frame, 'X') a key given at the start of that loop of polling (counted from 1)
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(HERE, '..', '..', 'stalk', 'tools'))   # rt11play.py
import rt11play as R
import pyte

SAV = os.environ.get('KOSMOS_SAV', os.path.join(HERE, 'KOSMOS.SAV'))   # fetch.sh puts it here
FRAME_PCS = (0o2040, 0o30406)          # the main wait's batch, the phasers' poll
TITLE_PC = 0o3372                      # the title's poll (it prints the title again when no key)
CLASS_PC = 0o3546                      # the class prompt's poll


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

    def poll(self):
        pass

    def put(self, b):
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


def code(k):
    return ord(k) if isinstance(k, str) else k


class Machine(R.Machine):
    def __init__(self, script, frames, sav=SAV):
        self.term = Term()
        super().__init__(open(sav, 'rb').read(), self.term, 0)
        self.script = list(script)
        self.max_frames = frames
        self.frame = 0
        self.shots = []
        self.polls = 0

    def head(self, kind):
        return self.script[0] if self.script and self.script[0][0] == kind else None

    def step(self):
        pc = self.r[7]
        if pc in FRAME_PCS:
            self.frame += 1
            self.shots.append(('F', self.term.text()))
            if self.head('f') and self.script[0][1] <= self.frame:
                self.term.keys.append(code(self.script.pop(0)[2]))
            if self.max_frames is not None and self.frame >= self.max_frames:
                raise Stop()
        super().step()

    def emt(self, code_):
        r = self.r
        if code_ == 0o340:                    # .TTYINR: never waits (SJ)
            pc = r[7] - 2
            if pc == CLASS_PC and not self.term.keys:
                if not self.head('s'):
                    raise Stop()
                if self.polls >= self.script[0][1]:
                    self.term.keys.append(code(self.script.pop(0)[2]))
                    self.polls = 0
                else:
                    self.polls += 1
            elif not self.term.keys and (pc == TITLE_PC or self.rw(r[7]) == 0o103776):
                self.shots.append(('K', self.term.text()))
                if not self.head('k'):
                    raise Stop()
                self.term.keys.append(code(self.script.pop(0)[1]))
            if self.term.keys:
                r[0], self.c = self.term.keys.pop(0), 0
            else:
                self.c = 1
            return
        if code_ == 0o350:
            self.shots.append(('E', self.term.text()))
            raise Stop()
        return super().emt(code_)


class Run:
    pass


def run(script, frames=None, sav=SAV, limit=3_000_000_000):
    m = Machine(script, frames, sav)
    try:
        for _ in range(limit):
            m.step()
    except (Stop, R.Halt):
        pass
    res = Run()
    res.shots = m.shots
    res.machine = m
    return res
