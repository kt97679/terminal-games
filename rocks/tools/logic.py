#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""logic.py - the rules of rocks.sh, each in a scene set up for it (ROCKS_TEST=1: rocks, the ship and a saucer
placed, keys given frame by frame; see the top of test_main in rocks.sh): a shot breaks a large rock into two medium
(20 points), a medium into two small (50), a small to dust (100); four shots in flight at most, one every third
frame at most, each lasting 35 frames; space wraps round; a turn key speeds the ship's spin up (96/65536 of a turn a
frame, to at most 6/256 a frame) and the other one slows it, and it spins on, slowing a 64th a frame, until it
stops; with -m (MOMENTUM 0) it turns 6/256 a frame while the key is held, and no more; the ship thrusts, drifts
slower and no faster than its top speed; a rock hitting the ship destroys it and scores; a new ship comes in the
middle 75 frames later, if nothing is near there; the last ship lost, the game is over and the best score kept; a
ship more at 10000; a cleared field brings the next wave, 2 + 2 x wave rocks, up to 11; hyperspace: gone 24 frames,
then somewhere, at rest, nothing hitting it meanwhile; saucers: when they come, large and small by the score, 200
and 1000 points, they leave at the far edge, their shots destroy the ship and break rocks (no points), a saucer and
a rock destroy each other, the small one aims at the ship.

    python3 rocks/tools/logic.py
"""
import math
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.environ.get('ROCKS_SH', os.path.join(HERE, '..', 'rocks.sh'))
results = []


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-72s %s' % ('ok  ' if ok else 'FAIL', name, info))


class F:
    """a frame's state, as test_state prints it"""

    def __init__(self, line):
        parts = [p.split() for p in line.split('|')]
        (self.frame, self.mode, self.score, self.ships, self.wave, self.best) = map(int, parts[0][1:7])
        s = list(map(int, parts[1][1:]))
        self.alive, self.hyp, self.x, self.y, self.a, self.vx, self.vy, self.w = s
        r = list(map(int, parts[2][1:]))
        self.nrocks = r[0]
        self.rocks = [tuple(r[k:k + 3]) for k in range(1, len(r), 3)]
        b = list(map(int, parts[3][1:]))
        self.shots = b[0]
        self.shotat = [tuple(b[k:k + 2]) for k in range(1, len(b), 2)]
        u = list(map(int, parts[4][1:]))
        self.saucer, self.ux, self.uy = u
        self.ushots = int(parts[5][-1])


def play(*lines):
    """the frames of a script (80x24: the world 1335 x 768 units)"""
    script = ['size 80x24', 'seed 3'] + list(lines)
    env = dict(os.environ, ROCKS_TEST='1', HOME='/nonexistent')
    r = subprocess.run(['bash', SH], input='\n'.join(script) + '\n', capture_output=True, text=True, env=env)
    if r.stderr:
        print(r.stderr[:500])
    return [F(l) for l in r.stdout.splitlines() if l.startswith('F ')]


# shots and rocks
fs = play('new', 'clear', 'ship 667 384 0', 'rock 3 667 250 0 0', 'f 1 f', 'f 20')
hit = next((f for f in fs if f.score), None)
check('a shot breaks a large rock: two medium ones, 20 points',
      hit and hit.score == 20 and hit.nrocks == 2 and all(r[0] == 2 for r in hit.rocks), hit and hit.rocks)
fs = play('new', 'clear', 'ship 667 384 0', 'rock 2 667 300 0 0', 'f 1 f', 'f 20')
hit = next((f for f in fs if f.score), None)
check('a medium one: two small, 50', hit and hit.score == 50 and hit.nrocks == 2 and all(r[0] == 1 for r in hit.rocks))
fs = play('new', 'clear', 'ship 667 384 0', 'rock 1 667 300 0 0', 'rock 3 100 100 0 0', 'f 1 f', 'f 20')
hit = next((f for f in fs if f.score), None)
check('a small one: dust, 100', hit and hit.score == 100 and hit.nrocks == 1)
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 0', 'f 40 f')
check('shots: one every third frame, four in flight at most', max(f.shots for f in fs) == 4 and
      [f.shots for f in fs[:4]] == [1, 1, 1, 2], [f.shots for f in fs[:14]])
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 64', 'f 1 f', 'f 40')
life = sum(1 for f in fs if f.shots)
check('a shot lasts 35 frames', life == 35, life)
check('a shot goes 11 units a frame, from the nose', fs[1].shotat[0][0] - fs[0].shotat[0][0] == 11 and
      fs[0].shotat[0][0] - 667 == 33 and fs[0].shotat[0][1] == 384, fs[0].shotat)
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 1200 384 64', 'f 1 f', 'f 40')
wrapped = [f.shotat[0][0] for f in fs if f.shots]
check('space wraps round: the shot leaves at the right, comes in at the left', max(wrapped) > 1320 and
      min(wrapped) < 15, '%d ... %d' % (max(wrapped), min(wrapped)))

# the ship
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 0', 'f 30 r', 'f 400')
w = [f.w for f in fs]
check('a turn key held: the spin faster each frame, 96 more and a 64th less, to 6/256 of a turn a frame',
      w[0] == 94 and all(w[k + 1] > w[k] for k in range(17)) and set(w[18:30]) == {1536}, w[:20])
turned = 0
ok = True
for f in fs:
    turned += f.w
    ok = ok and f.a == (turned >> 8) & 255
check('... the ship turning by its spin each frame', ok and fs[29].a != fs[0].a)
check('let go: it spins on, a 64th slower each frame', w[30] == 1512 and all(w[k + 1] < w[k] for k in range(30, 200))
      and 500 < w[94] < 600 and fs[31].a != fs[30].a, (w[30], w[94]))
check('... until it stops, from its top spin 1.4 turns on', w[-1] == 0 and fs[-1].a == fs[-2].a and
      1.3 < (sum(w[30:]) / 65536) < 1.45, sum(w[30:]) / 65536)
fs2 = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 0', 'f 30 r', 'f 10 l', 'f 30 l')
check('the other key slows it faster, then spins it the other way', fs2[39].w < w[39] - 800 and
      fs2[39].w > 0 and fs2[-1].w < 0, (w[39], fs2[39].w, fs2[-1].w))
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 0', 'set MOMENTUM 0', 'f 10 r', 'f 10 l', 'f 1 l',
          'f 5')
check('-m: it turns 6/256 a frame while a key is held, both ways', fs[9].a == 60 and fs[19].a == 0 and
      fs[20].a == 250, (fs[9].a, fs[19].a, fs[20].a))
check('... and not at all when let go', all(f.a == 250 and f.w == 0 for f in fs[21:]))
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 64', 'f 200 t', 'f 60')
vmax = max(f.vx for f in fs)
check('thrust: faster each frame, no faster than 8 units a frame', fs[1].vx > fs[0].vx > 0 and 1900 <= vmax <= 2048,
      vmax)
check('without it, the ship slows down', fs[-1].vx < fs[199].vx / 2, (fs[199].vx, fs[-1].vx))
fs = play('new', 'clear', 'ship 667 384 0', 'rock 2 667 360 0 0', 'f 3')
f = fs[0]
check('a rock hitting the ship: the ship lost, the rock broken, its points', f.alive == 0 and f.ships == 2 and
      f.score == 50 and f.nrocks == 2, (f.alive, f.ships, f.score, f.nrocks))
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'set SCORE 9990', 'rock 1 667 330 0 0', 'ship 667 384 0',
          'f 1 f', 'f 10')
crash = play('new', 'clear', 'ship 667 384 0', 'rock 2 667 360 0 0', 'set SCORE 9990', 'f 1')[0]
check('a ship more at 10000, the points of a crash counting too', fs[-1].ships == 4 and fs[-1].score == 10090 and
      crash.ships == 3 and crash.score == 10040, (fs[-1].ships, crash.ships))
fs = play('new', 'clear', 'ship 667 384 0', 'set SW 900', 'rock 1 667 370 0 0', 'rock 3 100 100 0 0', 'f 100')
back = next((k for k, f in enumerate(fs) if k and f.alive), None)
check('a new ship in the middle, 75 frames later, pointing up, not spinning', fs[0].alive == 0 and back == 76 and
      (fs[back].x, fs[back].y, fs[back].a, fs[back].w) == (667, 384, 0, 0), back)
fs = play('new', 'clear', 'ship 667 384 0', 'rock 1 667 370 0 0', 'rock 3 667 520 0 0', 'f 300', 'clear',
          'rock 3 100 100 0 0', 'f 5')
back = next((k for k, f in enumerate(fs) if k and f.alive), None)
check('... not while a rock is near the middle', back == 300, back)
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'set SHIPS 1', 'set BEST 5', 'set SCORE 70',
          'rock 1 667 370 0 0', 'ship 667 384 0', 'f 200')
check('the last ship lost: the game over, the best score kept, no ship more', fs[0].mode == 2 and fs[0].ships == 0
      and fs[0].best == 170 and not any(f.alive for f in fs), (fs[0].mode, fs[0].ships, fs[0].best))

# waves
fs = play('new', 'clear', 'ship 667 384 0', 'rock 1 667 300 0 0', 'f 1 f', 'f 100')
nxt = next((f for f in fs if f.wave == 2), None)
gap = next(k for k, f in enumerate(fs) if f.nrocks == 0)
check('a cleared field: the next wave 90 frames later, 6 rocks', nxt and nxt.nrocks == 6 and
      fs.index(nxt) - gap == 89, (nxt and nxt.nrocks, fs.index(nxt) - gap if nxt else None))
waves = []
for w in (1, 3, 4, 5, 9):
    fs = play('new', 'clear', 'set WAVE %d' % w, 'f 91')
    waves.append(fs[-1].nrocks)
check('waves: 2 + 2 x wave rocks, up to 11', waves == [6, 10, 11, 11, 11], waves)
fs = play('new', 'clear', 'ship 667 384 0', 'set WAVE 3', 'f 91')
near = min(math.hypot(r[1] - 667, r[2] - 384) for r in fs[-1].rocks)
fs2 = play('new', 'clear', 'ship 1330 5 0', 'set WAVE 3', 'f 91')
near2 = min(math.hypot(min(abs(r[1] - 1330), 1335 - abs(r[1] - 1330)), min(abs(r[2] - 5), 768 - abs(r[2] - 5)))
            for r in fs2[-1].rocks)
check('... coming in at the edges, away from the ship, wherever it is', near > 300 and near2 > 190 and
      all(min(r[1], 1335 - r[1], r[2], 768 - r[2]) < 10 for r in fs[-1].rocks), (int(near), int(near2)))

# hyperspace
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 64', 'f 20 tr', 'f 1 h', 'rock 3 667 384 0 0', 'f 30')
gone = [k for k, f in enumerate(fs) if f.hyp]
back = fs[gone[-1] + 1]
check('hyperspace: gone 24 frames, nothing hitting it there', len(gone) == 24 and fs[gone[-1]].ships == 3)
check('... then somewhere else, at rest, not spinning', back.alive and not back.hyp and
      (back.vx, back.vy, back.w) == (0, 0, 0) and fs[gone[0]].w > 0 and
      (back.x, back.y) != (fs[gone[0]].x, fs[gone[0]].y), (back.x, back.y))

# saucers
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 0', 'f 610')
come = next((k for k, f in enumerate(fs) if f.saucer), None)
check('the first saucer after 20 seconds (600 frames), a large one below 10000', come == 599 and
      fs[come].saucer == 1 and fs[come].ux in (0, 1334), (come, fs[come].saucer if come else None))
sizes = []
for score in (0, 20000, 50000):
    for seed in range(1, 9):
        fs = play('seed %d' % seed, 'new', 'clear', 'rock 3 100 100 0 0', 'set SCORE %d' % score,
                  'set UTIME 1', 'ship 667 384 0', 'f 2')
        sizes.append((score, fs[-1].saucer))
small = {s: sum(1 for sc, z in sizes if sc == s and z == 2) for s in (0, 20000, 50000)}
check('small saucers: few below 10000, most above, all from 40000', small[0] <= 4 and small[20000] >= 4 and
      small[50000] == 8, small)
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 0', 'saucer 1 667 200 0 0', 'f 1 f', 'f 20')
check('a shot at a large saucer: 200', any(f.score == 200 and not f.saucer for f in fs))
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 0', 'saucer 2 667 200 0 0', 'f 1 f', 'f 20')
check('at a small one: 1000', any(f.score == 1000 and not f.saucer for f in fs))
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 600 0', 'saucer 1 1300 200 512 0', 'f 20')
check('a saucer leaves at the far edge', fs[0].saucer == 1 and not fs[-1].saucer, [f.saucer for f in fs[:12]])
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 0', 'set SCORE 50000', 'saucer 2 500 384 0 0',
          'f 150')
lost = next((k for k, f in enumerate(fs) if not f.alive), None)
check('the small saucer\'s shots find the ship: lost, no points', lost is not None and fs[lost].ships == 2 and
      fs[lost].score == 50000, lost)
fs = play('new', 'clear', 'ship 667 700 0', 'rock 2 667 500 0 0', 'set SCORE 50000', 'saucer 2 667 384 0 0',
          'set UFT 1', 'f 30')
broke = next((f for f in fs if f.nrocks == 2), None)
check('its shot breaks a rock, for no points', broke and broke.score == 50000 and broke.alive, broke and broke.rocks)
fs = play('new', 'clear', 'ship 667 700 0', 'rock 3 400 384 0 0', 'saucer 1 340 384 0 0', 'set UFT 99', 'f 3')
check('a saucer and a rock: both destroyed, no points', fs[0].saucer == 0 and fs[0].nrocks == 2 and fs[0].score == 0)
fs = play('new', 'clear', 'rock 3 100 100 0 0', 'ship 667 384 0', 'saucer 1 667 400 0 0', 'f 1')
check('the ship and a saucer: both destroyed, its points', fs[0].alive == 0 and fs[0].saucer == 0 and
      fs[0].score == 200)

print('logic: %d of %d checks passed' % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
