#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""bot.py - a player for spcorig.py, so that compare.py's games go on: it looks at the screen, goes under an
invader (the lowest ones first, a spaceship now and then) and fires; after a game it plays again, a few times.

As a module: Player(rng, games) - a callable for spcorig.run(script, player=...).
"""
import random


class Player:
    def __init__(self, rng, games=3, dodge=0.5):
        self.rng, self.games, self.dodge = rng, games, dodge
        self.target, self.wait = None, 0

    def __call__(self, m, waiting):
        if waiting:                                     # the end of a game: again, or the end
            if self.games <= 0:
                return None
            self.games -= 1
            return 13
        if self.wait:
            self.wait -= 1
            return None
        self.wait = self.rng.choice([0, 0, 1, 2, 3])
        lines = m.term.screen.display
        base = lines[23].find('-- --')
        if base < 0:
            return None
        gun = base + 2                                  # the missile's column (0-based): BASEX + 2 - 1
        if self.rng.random() < self.dodge:              # a bomb right above: step away
            for y in range(19, 23):
                if 'O' == lines[y][gun:gun + 1]:
                    return ord(self.rng.choice(',.'))
        ship = lines[2].find('=O=') if self.rng.random() < 0.3 else -1
        if ship < 0:
            ship = lines[2].find('*')
        cols = []
        for y in range(22, 3, -1):
            for x, ch in enumerate(lines[y]):
                if ch == 'O' and 0 < x < 79 and lines[y][x - 1] == '-' and lines[y][x + 1] == '-':
                    cols.append(x)
            if cols:
                break
        if ship >= 0 and self.rng.random() < 0.5:
            want = ship + 1
        elif cols:
            if self.target not in cols:
                self.target = self.rng.choice(cols)
            want = self.target
        else:
            return ord(' ') if self.rng.random() < 0.3 else None
        if gun < want - 1:
            return ord('.')
        if gun > want + 1:
            return ord(',')
        return ord(' ')
