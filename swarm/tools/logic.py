#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""logic.py - the rules of swarm.sh, scene by scene, with SWARM_TEST=1 (no terminal, no clock): the swarm (its
rows, its sway), the ship (its speed, the edges), the shot (its speed, one in the air), the points (in formation,
diving, a commander after its guards), a dive (the loop out, a commander's guards, the diver's shots - how many at
each level, aimed), the diver off the bottom and back into its place, a ship lost to a shot and to a diver, a ship
again when it is clear, the extra ship, the game over, the next wave; the dives (no more at once than the level
allows, from the ends of the rows); two players; the simulated player at each level.

usage: logic.py
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.path.abspath(os.environ.get('SWARM_SH', os.path.join(HERE, '..', 'swarm.sh')))
sys.path.insert(0, HERE)
import bot  # noqa: E402

results = []


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def run(script):
    r = subprocess.run(['bash', SH], input=script, capture_output=True, text=True, env=dict(os.environ, SWARM_TEST='1'))
    if r.stderr:
        print(r.stderr)
    return [bot.parse(ln) for ln in r.stdout.splitlines() if ln.startswith('F ')]


def diver(st, s):
    for d in st['divers']:
        if d[0] == s:
            return d
    return None


still = 'seed %d\nlevel %d\nnew\nset WT 9999\nset FV 0\nset FX 256\n'      # no dives, the swarm still, its left at 16


def main():
    st = run('seed 1\nnew\nf 1\n')[0]
    rows = [sum(1 for s in st['formation'] if bot.SLOTS[s][0] == r) for r in range(5)]
    check('the swarm: 36 in five rows - 2 commanders, 6 guards, 8, 10, 10 drones', st['nalive'] == 36 and
          rows == [2, 6, 8, 10, 10], str(rows))
    out = run('seed 1\nnew\nset WT 9999\nf 400\n')
    fx = [o['fx'] for o in out]
    check('it sways from side to side, on the field (its left 3 to 21 dots)', min(fx) == 3 and max(fx) == 21,
          '%d..%d' % (min(fx), max(fx)))

    out = run(still % (1, 2) + 'ship 0 80\nf 10 l\nf 60 l\nf 200 r\n')
    x = [o['p'][0]['x'] for o in out]
    check('the ship: 2 dots a frame, from 5 to 155 dots (its middle)', x[9] == 60 and x[69] == 5 and x[-1] == 155,
          '%d %d %d' % (x[9], x[69], x[-1]))
    out = run(still % (1, 2) + 'clear\nalien 31 1 0 0 42\nship 0 80\nf 1 f\nf 5 f\nf 20\n')
    y = [o['p'][0]['shot'] for o in out]
    check('the shot: 5 dots a frame up from the nose; fire again in the air - nothing', y[:6] == [79, 74, 69, 64, 59, 54]
          and y[16] == -1, str(y[:18]))

    sc = []
    for scene in ('ship 0 20\nf 1 f\nf 15\n',                               # under column 0: a drone of row 4
                  'clear\nalien 2 2 0 44 15\nship 0 48\nf 1 f\nf 15\n',      # a guard (slot 2, column 2)
                  'clear\nalien 0 3 0 58 6\nship 0 62\nf 1 f\nf 20\n'):     # a commander (slot 0, column 3)
        out = run(still % (1, 2) + scene)
        sc.append(out[-1]['p'][0]['score'])
    check('shot down in formation: a drone 30, a guard 50, a commander 60', sc == [30, 50, 60], str(sc))
    sc = []
    for kind in (1, 2, 3):
        out = run(still % (1, 2) + 'clear\nalien 30 %d 2 70 40\nship 0 74\nf 1 f\nf 10\n' % kind)
        sc.append(out[-1]['p'][0]['score'])
    check('diving: a drone 60, a guard 100, a commander 150', sc == [60, 100, 150], str(sc))
    out = run(still % (1, 2) + 'f 1\ndive 0\nf 3\nkill 2 0\nf 1\nkill 3 0\nf 1\nkill 0 0\nf 1\n')
    d = out[1]['divers']
    check('a commander dives with two guards from below it (columns 2 to 4)', [(s, m) for s, m, x, y in d] ==
          [(0, 1), (2, 4), (3, 4)], str(d))
    sc = [o['p'][0]['score'] for o in out]
    check('its guards shot down, 100 each, then the commander: 150 and 100 for each guard', sc[4] == 100 and
          sc[5] == 200 and sc[6] == 550, str(sc[3:]))

    out = run(still % (1, 2) + 'f 1\ndive 27\nf 40\n')                  # a drone at column 1: out to the left
    path = [diver(o, 27) for o in out[1:]]
    x0, y0 = 30, 42
    check('the loop: up 10 dots and over, out 20 to the left (column 1), in 32 frames', min(p[3] for p in path[:32]) ==
          y0 - 10 and path[31][2] == x0 - 20 and path[31][1] == 2 and path[30][1] == 1,
          '%s %s' % (path[15], path[31]))
    out = run(still % (1, 2) + 'f 1\ndive 35\nf 32\n')                  # column 9: to the right
    check('from column 9: out to the right', diver(out[-1], 35)[2] == 16 + 9 * 14 + 20, str(diver(out[-1], 35)))
    counts = []
    for lv in (1, 2, 3):
        out = run(still % (2, lv) + 'ship 0 60\nf 1\ndive 30\nf 90\n')
        n, prev = 0, 0
        for o in out:
            k = len(o['shots'])
            n += max(0, k - prev)
            prev = k
        counts.append(n)
    check('a diver\'s shots: 1 at level 1, 2 at level 2, 3 at level 3', counts == [1, 2, 3], str(counts))
    out = run(still % (2, 2) + 'ship 0 20\nf 1\ndive 30\nf 60\n')
    sh = [o['shots'] for o in out if o['shots']]
    first = sh[0][0]
    later = [s for s in sh if len(s) == 1][-1][0]
    check('its shot comes down towards the ship', later[1] > first[1] and abs(later[0] - 20) < abs(first[0] - 20),
          '%s -> %s' % (first, later))
    out = run(still % (1, 2) + 'clear\nalien 30 1 2 10 84\nship 0 120\nf 60\n')
    m = [(diver(o, 30) or (30, 0, 0, 0))[1:] for o in out]
    top = next(i for i, d in enumerate(m) if d[0] == 3)
    back = next(i for i, o in enumerate(out) if 30 in o['formation'])
    check('off the bottom: back in at the top, down into its place (slot 30: 6 + 4 x 9 = 42)',
          m[top][2] == -8 and m[back - 1][0] == 3 and back - top <= 35, '%s at %d, back at %d' % (m[top], top, back))

    out = run(still % (1, 2) + 'clear\nalien 30 1 2 60 30\nset AF[30] 1\nship 0 78\nf 40\n')
    lost = next((i for i, o in enumerate(out) if o['p'][0]['state'] != 1), None)
    check('a diver\'s shot on the ship: the ship lost, two left', lost is not None and out[lost]['p'][0]['ships'] == 2
          and diver(out[lost], 30)[3] < 70, 'frame %s' % lost)
    out = run(still % (1, 2) + 'clear\nalien 30 1 2 76 70\nship 0 80\nf 20\n')
    lost = next((i for i, o in enumerate(out) if o['p'][0]['state'] != 1), None)
    check('a diver into the ship: both gone, the diver\'s 60 points to the ship', lost is not None and
          out[lost]['nalive'] == 0 and out[lost]['p'][0]['score'] == 60, str(lost))
    out = run(still % (1, 2) + 'set WT 0\nclear\nalien 30 1 2 76 70\nship 0 80\nalien 31 1 0 0 42\nset DIVET 9999\n'
              'f 100\n')
    lost = next(i for i, o in enumerate(out) if o['p'][0]['state'] != 1)
    back = next((i for i, o in enumerate(out) if i > lost and o['p'][0]['state'] == 1), None)
    check('a ship again 75 frames (two and a half seconds) later, in the middle', back is not None and
          back - lost == 75 and out[back]['p'][0]['x'] == 80, '%s %s' % (lost, back))
    out = run(still % (1, 2) + 'set PS[0] 6990\nship 0 20\nf 1 f\nf 15\n')
    check('7000 points: a ship more', out[-1]['p'][0]['ships'] == 4, str(out[-1]['p'][0]))
    out = run(still % (1, 2) + 'set PL[0] 1\nclear\nalien 30 1 2 76 70\nalien 31 1 0 0 42\nship 0 80\nf 20\n')
    check('the last ship lost: the game over', out[-1]['mode'] == 2 and out[-1]['p'][0]['state'] == -1)
    out = run(still % (1, 2) + 'clear\nalien 26 1 0 16 42\nship 0 20\nf 1 f\nf 40\n')
    w = [o['wave'] for o in out]
    check('the swarm shot down: the next wave, 36 again', w[0] == 1 and w[-1] == 2 and out[-1]['nalive'] == 36,
          str(out[-1]['nalive']))

    for lv in (1, 3):
        out = run('seed 7\nlevel %d\nnew\nship 0 5\nf 1200\n' % lv)
        most, fair = 0, True
        for a, b in zip(out, out[1:]):
            most = max(most, sum(1 for d in b['divers'] if d[1] in (1, 2)))
            for s, m, x, y in b['divers']:
                if m == 1 and diver(a, s) is None:                 # a new dive: from the end of a row
                    r, c = bot.SLOTS[s]
                    row = [bot.SLOTS[t][1] for t in a['formation'] if bot.SLOTS[t][0] == r]
                    fair = fair and (c - 1 not in row or c + 1 not in row)
        check('level %d: no more than %d diving at once (but guards with a commander), from the ends of the rows' %
              (lv, (2, 3, 4)[lv - 1]), most <= (2, 3, 4)[lv - 1] and most > 0 and fair, 'at most %d' % most)

    out = run('seed 1\nplayers 2\nnew\nset WT 9999\nf 5 lR\nf 1 F\nf 2\n')
    p0, p1 = out[-1]['p']
    check('two players: the ships at a third and two thirds, each on its keys, its own shot', p0['x'] == 43 and
          p1['x'] == 116 and p1['shot'] >= 0 and p0['shot'] == -1, '%s %s' % (p0, p1))
    out = run('seed 1\nplayers 2\nnew\nset WT 9999\nset FV 0\nset FX 256\n'
              'set PL[0] 1\nclear\nalien 30 1 2 39 70\nalien 31 1 0 0 42\nship 0 43\nf 20\n')
    check('one player out: the game goes on for the other', out[-1]['mode'] == 1 and out[-1]['p'][0]['state'] == -1 and
          out[-1]['p'][1]['state'] == 1)

    waves = []
    for lv in (1, 2, 3):
        r = [bot.play(lv, seed, 2500, 1, False) for seed in (11, 12)]
        waves.append(sum(g['waves'] for g in r))
        print('     the simulated player at level %d: %s' % (lv, '; '.join('%d frames, waves %d, score %d' % (
            g['frames'], g['waves'], g['score'][0]) for g in r)))
    check('the simulated player (2500 frames, two seeds): fewer waves shot down at each level up', waves[0] > waves[1]
          > waves[2] and waves[0] >= 4, str(waves))
    print('%d checks, %d failed' % (len(results), results.count(False)))
    return 0 if all(results) else 1


if __name__ == '__main__':
    sys.exit(main())
