#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""timing.py - frame durations of the original under a model: IPS instructions a second, a DL11 line of
BAUD (a character takes 10/BAUD s, the program waits for the line before each one)."""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import marsorig as O
IPS, BAUD = 500000, 4800

class TM(O.Machine):
    def __init__(self, *a):
        super().__init__(*a)
        self.t = 0.0; self.line_free = 0.0; self.steps = 0; self.chars = 0
        self.log = []; self.t0 = None
    def step(self):
        if self.r[7] == O.FRAME_PC and self.ingame:
            if self.t0 is not None:
                self.log.append((self.t - self.t0, self.steps, self.chars))
            self.t0, self.steps, self.chars = self.t, 0, 0
        self.steps += 1
        self.t += 1.0 / IPS
        super().step()
    def io_write(self, a, v):
        if a == 0o177566:
            self.t = max(self.t, self.line_free)
            self.line_free = self.t + 10.0 / BAUD
            self.chars += 1
        return super().io_write(a, v)

def measure(klass, seed=1000, frames=600, keys=()):
    script = [('k', 'N'), ('l', 'ABC'), ('k', 'Y'), ('seed', seed, str(klass))] + list(keys)
    m = TM(script, b'', frames)
    try: m.run()
    except (O.Stop, O.R.Halt): pass
    return m.log

if __name__ == '__main__':
    for k in range(6):
        log = measure(k, keys=[('f', 10, '6'), ('f', 200, '4'), ('f', 400, '9')] + [('f', f, ' ') for f in range(30, 600, 37)])
        ts = [x[0] for x in log[5:]]
        st = [x[1] for x in log[5:]]
        ch = [x[2] for x in log[5:]]
        print('class %d: frames %d, mean %.2f ms (min %.2f max %.2f), steps mean %d (min %d), chars mean %.1f, fps %.1f'
              % (k, len(ts), 1000 * sum(ts) / len(ts), 1000 * min(ts), 1000 * max(ts), sum(st) / len(st), min(st), sum(ch) / len(ch), len(ts) / sum(ts)))
