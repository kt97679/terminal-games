#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""timing.py - the time a frame of Spacewar! 3.1 took on the PDP-1, as spacewar.sh reckons it: the tape is run in
pdp1.py (5-microsecond memory cycles, 50 microseconds a point on the Type 30) under made-up pilots, and the time
of each frame, less its busy wait (15 microseconds a turn of "count \\mtc, ."), is fitted by least squares to the
work done in it, counted as spacewar.sh can count it: the collision tests, the stars looked at and shown, the ship
calcs, gravity and its divides, the points of outlines, exhaust, sun and explosions, the calcs of each kind, the
new games. spacewar.sh's CUS (and its 5568 microseconds to begin with) are what this prints.

    python3 spacewar/tools/timing.py            the fit, its error, the line for spacewar.sh
    python3 spacewar/tools/timing.py --check    and whether spacewar.sh has that line
(needs numpy; compare.py --time checks the model against the tape on other runs)
"""
import os
import re
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import compare  # noqa: E402
from pdp1 import PDP1, load_tape  # noqa: E402

# instructions counted where they are executed (in the tape's core)
AT = {0o1734: 'ml2', 0o1737: 'mx1', 0o1145: 'fin', 0o1223: 'fin', 0o1301: 'fin', 0o1357: 'fin', 0o2310: 'ss',
      0o2314: 'ss', 0o2357: 'grav', 0o2413: 'idv', 0o2052: 'mex', 0o2136: 'tcr', 0o2170: 'hp1', 0o2246: 'hp3',
      0o2714: 'pof', 0o1621: 'a2', 0o2003: 'calc', 0o2047: 'isp'}
# spacewar.sh's order (its C_ names)
NAMES = ['ml2', 'mx1', 'fin', 'star', 'ss', 'grav', 'idv', 'ship', 'flame', 'sun', 'mexp', 'mex', 'tcr', 'hp1',
         'hp3', 'pof', 'a2', 'calc', 'other']
RUNS = ((3, 0), (11, 0), (12, 0o24), (13, 0o44), (14, 0o2), (15, 0o1), (16, 0o5))   # seed, sense switches


def point_kind(pc):
    """a dpy by where it is: the compiled outlines, the sun, the heavens, an explosion, exhaust (the centre point
    of a ship, before sp5, counts with the ship calc)"""
    if pc >= 0o3772:
        return 'ship'
    if 0o650 <= pc < 0o1130:
        return 'sun'
    if 0o1137 <= pc < 0o1444:
        return 'star'
    if 0o2052 <= pc < 0o2136:
        return 'mexp'
    if 0o2310 <= pc < 0o2735:
        return 'flame' if pc > 0o2540 else None
    return 'other'                          # torpedoes, hyperspace


class Counting(PDP1):
    def iot(self, ir):
        if ir & 0o77 == 0o07 and not ir & 0o10000:
            k = point_kind((self.pc - 1) & 0o7777)
            if k:
                self.f[k] = self.f.get(k, 0) + 1
        PDP1.iot(self, ir)


def frames(seed, switches, n=2500):
    m = Counting()
    m.f = {}
    m.read_in(load_tape(os.path.join(HERE, 'spacewar3.1_24-sep-62.bin')))
    m.run(until=lambda m: m.pc < 0o7000, limit=10 ** 6)
    m.ss = switches
    cw = [0]
    m.controls = lambda m: cw[0]
    m.run(until=lambda m: m.pc == compare.ML0)
    for line in compare.made_up(seed, n, switches, 0):
        p = line.split()
        if p[0] != 'f':
            continue
        cw[0] = int(p[2], 8)
        for _ in range(int(p[1])):
            t0, m.f = m.t, {}
            m.step()
            while m.pc != compare.ML0:
                k = AT.get(m.pc)
                if k:
                    m.f[k] = m.f.get(k, 0) + 1
                m.step()
            yield [m.t - t0 - 15 * m.f.get('isp', 0)] + [m.f.get(k, 0) for k in NAMES]


def main():
    rows = np.array([r for seed, sw in RUNS for r in frames(seed, sw)], float)
    y, X = rows[:, 0], np.hstack([np.ones((len(rows), 1)), rows[:, 1:]])
    c, *_ = np.linalg.lstsq(X, y, rcond=None)
    err = y - X @ c
    print('%d frames, %.1f ms on the average; the fit off by %.2f ms on the average, %.1f at most' %
          (len(rows), y.mean() / 1000, np.abs(err).mean() / 1000, np.abs(err).max() / 1000))
    base = int(round(c[0]))
    line = 'declare -ai CUS=(%s 15)' % ' '.join(str(int(round(v))) for v in c[1:])
    print('FT=%d' % base)
    print(line)
    if '--check' in sys.argv:
        sh = open(os.path.join(HERE, '..', 'spacewar.sh')).read()
        ok = line in sh and re.search(r'^\s*FT=%d$' % base, sh, re.M)
        print('timing: spacewar.sh %s' % ('has them' if ok else 'differs'))
        return 0 if ok else 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
