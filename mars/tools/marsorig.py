#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""marsorig.py - runs the original MARS.SAV (SMARS edition of games.dsk) in rt11play's PDP-11, with
RT-11 SJ keyboard calls, MARS.DAT kept in memory, and a script of keys; records the screen after every
frame of the game (the pass through the main loop at 10012) and at every prompt.

As a module: run(script, dat=b'', frames=None) -> Run with .frames (list of screens), .shots, .dat.
Script items:
  ('k', 'N')        a key, given when the program waits for one (EMT 340 followed by BCS)
  ('l', 'ABC')      a line for .GTLIN
  ('seed', n, '3')  the class key, given after n empty polls of the class prompt (n is the seed)
  ('f', frame, 'x') a key given at the start of that frame of the game
"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.append(os.path.join(HERE, '..', '..', 'stalk', 'tools'))   # rt11play.py
import rt11play as R
import pyte

SAV = os.environ.get('MARS_SAV', os.path.join(HERE, 'MARS.SAV'))   # fetch.sh puts it here
FRAME_PC = 0o10012          # top of the game's main loop
CLASS_POLL_PC = 0o7476      # EMT 340 of the class prompt (counts polls for the seed)
MENU_PC = 0o2502            # the menu prompt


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
    def __init__(self, script, dat, frames):
        self.term = Term()
        super().__init__(open(SAV, 'rb').read(), self.term, 0)
        self.script = list(script)
        self.dat = bytearray(dat)
        self.max_frames = frames
        self.frame = 0
        self.frames = []           # screen text after each frame
        self.shots = []            # (what, screen) at prompts
        self.polls = 0
        self.chan = {}
        self.ingame = False
        self.bot = None
        self.botkeys = []

    # ---------------------------------------------------------------- script
    def head(self, kind):
        return self.script[0] if self.script and self.script[0][0] == kind else None

    def give(self, ch):
        self.term.keys.append(ord(ch) if isinstance(ch, str) else ch)

    def step(self):
        pc = self.r[7]
        if pc == FRAME_PC:
            if self.ingame:
                self.frames.append(self.term.text())
            self.ingame = True
            self.frame += 1 if len(self.frames) else 0
            n = len(self.frames)
            while self.head('f') and self.script[0][1] <= n:
                self.give(self.script.pop(0)[2])
            if self.bot and self.ingame:
                k = self.bot(self, n)
                if k:
                    self.give(k)
                    self.botkeys.append(('f', n, k))
            if self.max_frames is not None and n >= self.max_frames:
                raise Stop()
        elif pc == MENU_PC and self.ingame:
            self.ingame = False
            self.shots.append(('results', self.term.text()))
            if not self.script:
                raise Stop()
        super().step()

    # ---------------------------------------------------------------- RT-11
    def emt(self, code):
        r = self.r
        if code == 0o340:                    # .TTYINR, as under SJ: never waits
            pc = r[7] - 2
            nxt = self.rw(r[7])
            if pc == CLASS_POLL_PC:
                if not self.head('seed'):
                    raise Stop()
                if self.polls >= self.script[0][1]:
                    self.give(self.script.pop(0)[2])
                    self.polls = 0
                else:
                    self.polls += 1
            elif not self.term.keys and nxt == 0o103776:
                if not self.head('k'):
                    raise Stop()
                self.shots.append(('key', self.term.text()))
                self.give(self.script.pop(0)[1])
            k = self.term.getkey() if self.rw(0o44) & 0o10000 else self.term.getline_char()
            if k is None:
                self.c = 1
            else:
                r[0], self.c = k, 0
            return
        if code == 0o345 and self.rw(r[6] + 4) & 1:     # .GTLIN
            sp = r[6]
            prompt, buf = self.rw(sp + 2), self.rw(sp + 6)
            r[6] = (sp + 8) & 0xffff
            a = prompt
            while prompt and self.rb(a) not in (0, 0o200):
                self.term.put(self.rb(a))
                a += 1
            if not self.head('l'):
                raise Stop()
            self.shots.append(('line', self.term.text()))
            line = self.script.pop(0)[1]
            for i, ch in enumerate(line):
                self.term.put(ord(ch))
                self.wb(buf + i, ord(ch))
            self.wb(buf + len(line), 0)
            self.term.put(0o15)
            self.term.put(0o12)
            self.c = 0
            return
        if code == 0o374:
            c = r[0] >> 8
            if c in (0, 3, 6):              # .WAIT .PURGE .CLOSE
                self.c = 0
                return
        if code == 0o375:
            blk = r[0]
            req = self.rb(blk + 1)
            if req == 1:                     # .LOOKUP MARS.DAT
                if not self.dat:
                    self.wb(0o52, 1)
                    self.c = 1
                    return
                r[0], self.c = len(self.dat) // 512, 0
                return
            if req == 2:                     # .ENTER
                self.dat = bytearray(512 * max(self.rw(blk + 4), 1))
                r[0], self.c = len(self.dat) // 512, 0
                return
            if req in (0o10, 0o11):          # .READW .WRITW
                block, buf, wcnt = self.rw(blk + 2), self.rw(blk + 4), self.rw(blk + 6)
                n = 2 * wcnt
                if req == 0o10:
                    data = self.dat[block * 512:block * 512 + n]
                    data += bytes(n - len(data))
                    for i, b in enumerate(data):
                        self.wb(buf + i, b)
                else:
                    end = block * 512 + n
                    if len(self.dat) < end:
                        self.dat += bytes(end - len(self.dat))
                    for i in range(n):
                        self.dat[block * 512 + i] = self.rb(buf + i)
                r[0], self.c = wcnt, 0
                return
            if req in (0o35, 0o31):          # .SCCA .PROTECT
                self.c = 0
                return
        return super().emt(code)


class Run:
    pass


def run(script, dat=b'', frames=None, bot=None):
    m = Machine(script, dat, frames)
    m.bot = bot
    try:
        m.run()
    except (Stop, R.Halt):
        pass
    out = Run()
    out.frames, out.shots, out.dat, out.machine = m.frames, m.shots, bytes(m.dat), m
    out.screen = m.term.text()
    out.botkeys = m.botkeys
    return out


if __name__ == '__main__':
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1000)
    ap.add_argument('--mode', default='N')
    ap.add_argument('--klass', default='3')
    ap.add_argument('--frames', type=int, default=300)
    ap.add_argument('--keys', default='', help='frame:key,... (key as a character or \\ooo)')
    ap.add_argument('--show', default='', help='frames to print, e.g. 1,10,100')
    a = ap.parse_args()
    script = [('k', a.mode), ('l', 'ABC'), ('k', 'Y'), ('seed', a.seed, a.klass)]
    for item in filter(None, a.keys.split(',')):
        f, k = item.split(':', 1)
        k = chr(int(k[1:], 8)) if k.startswith('\\') else k
        script.append(('f', int(f), k))
    res = run(script, frames=a.frames)
    print('frames', len(res.frames))
    for f in filter(None, a.show.split(',')):
        f = int(f)
        print('-' * 30, 'frame', f)
        print('\n'.join(res.frames[f - 1]).rstrip())
