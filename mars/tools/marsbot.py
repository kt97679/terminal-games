#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""bot.py - a simple player for the original MARS (reads its memory): moves the launcher under the
lowest saucer, a little ahead of it, fires, buys rockets when out of them."""
import random

def s16(v):
    return v - 0x10000 if v & 0x8000 else v

class Bot:
    def __init__(self, seed=1, skill=0.8):
        self.rng = random.Random(seed)
        self.skill = skill
        self.last = None
    def __call__(self, m, frame):
        w = m.rw
        if self.rng.random() > self.skill:
            return None
        slots = w(0o34444)
        pcol = w(0o2326)
        rb = m.rb
        # first a bomb falling on a living person or on the launcher: be under it and shoot it down
        danger = None
        for c in range(74):
            row = rb(0o36056 + c)
            if row and row >= 8:
                p = rb(0o36316 + c)
                alive = p and rb(0o37562 + p - 1) == 0
                if alive or abs(c - 1 - pcol) <= 3:
                    if danger is None or row > danger[0]:
                        danger = (row, c - 1)        # launcher's column with its barrel under the bomb
        if danger is not None:
            target = danger[1]
            if abs(target - pcol) == 0:
                k = '5' if self.last not in ('5', ' ') else ' '
            elif target < pcol:
                k = '7' if pcol - target > 6 else '4'
            else:
                k = '9' if target - pcol > 6 else '6'
            if k == self.last and k != ' ':
                k = ' '
            if w(0o41272) == 0 and self.rng.random() < 0.3:
                k = 'Q'
            self.last = k
            return k
        best = None
        for i in range(slots):
            a = 0o34662 + 10 * i
            row, x, dx, per = s16(w(a)), s16(w(a + 2)), s16(w(a + 4)), w(a + 6)
            if row <= 0:
                continue
            t = (20 - row) * (w(0o41300) + 1)          # cycles for a rocket to get there
            lead = x + dx * t // max(per, 1)
            if best is None or row > best[0]:
                best = (row, lead)
        if best is None:
            return None
        target = best[1] + 3 - 3                       # barrel at pcol+3, saucer body around x+3
        rockets = w(0o41272)
        if rockets == 0 and self.rng.random() < 0.05:
            return 'Q'
        if abs(target - pcol) <= 1:
            k = '5' if self.last != '5' else ' '
        elif target < pcol:
            k = '7' if pcol - target > 8 else '4'
        else:
            k = '9' if target - pcol > 8 else '6'
        if k == self.last and k != ' ':
            k = ' '
        self.last = k
        return k
