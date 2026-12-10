#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""logic.py - the rules of trails.sh, scene by scene, with TRAILS_TEST=1 (no terminal, no clock): the arena (walls
round the edge), the places the cycles start from (two, three, four), the countdown, a square a step, the turns (one
at a step, two asked for in time taken one after the other, a turn back the way it came ignored), the crashes (a
wall, its own trail, another's, two cycles into one square, two head on), the round won, no one winning, the trail
of a crashed cycle going and leaving the room open, the match won; the computer's riding (its count of the room, a
pocket refused, a crash avoided while there is a way out, the levels against each other).

usage: logic.py
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.path.abspath(os.environ.get('TRAILS_SH', os.path.join(HERE, '..', 'trails.sh')))
results = []


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def run(script):
    r = subprocess.run(['bash', SH], input=script, capture_output=True, text=True, env=dict(os.environ, TRAILS_TEST='1'))
    if r.stderr:
        print(r.stderr)
    out = []
    for ln in r.stdout.splitlines():
        p = ln.split()
        if p[0] == 'T':
            parts = ln.split('|')
            h = parts[0].split()
            st = dict(tick=int(h[1]), mode=int(h[2]), round=int(h[3]), winner=int(h[4]),
                      wins=[int(x) for x in parts[1].split()[1:]], c=[])
            for q in parts[2:]:
                v = q.split()
                st['c'].append(dict(x=int(v[1]), y=int(v[2]), d=int(v[3]), alive=int(v[4])))
            out.append(st)
        else:
            out.append(p)
    return out


def last(out):
    return [o for o in out if isinstance(o, dict)][-1]


def squares(out, tag):
    return [o for o in out if isinstance(o, list) and o[0] == tag]


def main():
    two = 'seed 1\nhumans 2\nriders 0\nnew\n'
    out = run(two + ''.join('square %d %d\n' % xy for xy in ((0, 0), (79, 10), (40, 0), (40, 45), (1, 1), (78, 44),
                                                                   (40, 23))))
    v = [int(p[3]) for p in squares(out, 'Q')]
    check('the arena: walls round the edge, open inside', v == [9, 9, 9, 9, 0, 0, 0], str(v))
    for n, want in ((2, [(10, 23, 1), (69, 22, 3)]), (3, [(10, 23, 1), (69, 22, 3), (40, 4, 2)]),
                    (4, [(10, 23, 1), (69, 22, 3), (40, 4, 2), (40, 41, 0)])):
        st = last(run('humans 1\nriders %d\nnew\ngo\nt 1\n' % (n - 1)))
        got = [(c['x'] - (c['d'] == 1) + (c['d'] == 3), c['y'] - (c['d'] == 2) + (c['d'] == 0), c['d']) for c in st['c']]
        check('%d cycles: their places and headings, facing the middle' % n, got == want, str(got))

    out = run(two + 't 76\n')
    modes = [o['mode'] for o in out]
    check('the countdown: 75 frames (two and a half seconds), then the riding', modes[73] == 1 and modes[74] == 2,
          '%s' % modes[70:77])
    out = run(two + 'go\nt 10\n')
    check('a square a step, straight on', [o['c'][0]['x'] for o in out] == list(range(11, 21)) and
          out[-1]['c'][1]['x'] == 59)
    out = run(two + 'go\nt 3 .u.\n')
    c = [(o['c'][0]['x'], o['c'][0]['y']) for o in out]
    check('a turn: taken at the next step', c == [(11, 23), (11, 22), (11, 21)], str(c))
    out = run(two + 'go\nt 1\nt 1 l\nt 1\n')
    c = [(o['c'][0]['x'], o['c'][0]['y'], o['c'][0]['d']) for o in out]
    check('a turn back the way it came: no turn', c == [(11, 23, 1), (12, 23, 1), (13, 23, 1)], str(c))
    out = run(two + 'go\nt 1\nturn 0 0\nturn 0 3\nt 3\n')
    c = [(o['c'][0]['x'], o['c'][0]['y']) for o in out]
    check('two turns asked for in one step (up, left): taken one a step - a U-turn', c ==
          [(11, 23), (11, 22), (10, 22), (9, 22)], str(c))
    out = run(two + 'go\nturn 0 0\nturn 0 2\nturn 0 1\nt 2\n')
    c = [(o['c'][0]['x'], o['c'][0]['y']) for o in out]
    check('up, then down (back the way the turn goes), then right: down refused', c == [(10, 22), (11, 22)], str(c))
    out = run(two + 'go\ncycle 0 2 10 3\nt 2\n')
    st = out[-1]
    check('into the wall: crashed, the other wins the round', st['c'][0]['alive'] == 0 and st['mode'] == 3 and
          st['winner'] == 1 and st['wins'] == [0, 1], str(st))
    out = run(two + 'go\ncycle 0 30 10 1\nt 1\nt 1 d\nt 1 l\nt 1 u\n')
    st = out[-1]
    check('into its own trail (right, down, left, up): crashed', st['c'][0]['alive'] == 0 and st['winner'] == 1,
          str(out[-2]['c'][0]))
    out = run(two + 'go\ncycle 0 20 10 2\ncycle 1 35 20 3\nt 16\n')
    st = out[-1]
    check('into another\'s trail: crashed, the other rides on', st['c'][1]['alive'] == 0 and st['c'][0]['alive'] == 1
          and st['winner'] == 0, '%s' % [(o['c'][1]['x'], o['c'][1]['alive']) for o in out])
    out = run(two + 'go\ncycle 0 20 10 1\ncycle 1 22 10 3\nt 1\n')
    st = out[-1]
    check('two into the same square: both crashed, no one wins the round', st['c'][0]['alive'] == 0 and
          st['c'][1]['alive'] == 0 and st['winner'] == -1 and st['wins'] == [0, 0], str(st))
    out = run(two + 'go\ncycle 0 20 10 1\ncycle 1 21 10 3\nt 1\n')
    st = out[-1]
    check('head on, side by side: both crashed', st['c'][0]['alive'] == 0 and st['c'][1]['alive'] == 0 and
          st['winner'] == -1, str(st))

    three = 'seed 2\nhumans 2\nriders 1\nset LEVEL 2\nnew\ngo\n'
    out = run(three + 'cycle 0 3 10 3\ncycle 1 69 44 0\nt 3\nsquare 2 10\nsquare 1 10\nt 16\nsquare 2 10\n'
              'square 1 10\n')
    q = squares(out, 'Q')
    ticks = [o for o in out if isinstance(o, dict)]
    check('three cycles, one crashed: the others ride on, the round goes on', ticks[2]['c'][0]['alive'] == 0 and
          ticks[-1]['mode'] == 2 and ticks[-1]['c'][1]['alive'] == 1)
    check('its trail goes, a second later: the squares open again', q[0][3] == q[1][3] == '1' and q[2][3] == '0' and
          q[3][3] == '0', str(q))

    out = run('seed 1\nhumans 2\nriders 0\nset ROUNDS 2\nnew\ngo\ncycle 0 2 10 3\nt 1\nt 76\ngo\ncycle 1 77 10 1\n'
              't 1\nt 80\n')
    ts = [o for o in out if isinstance(o, dict)]
    r2 = [o for o in ts if o['round'] == 2][0]
    check('a round won, the next round (all at their places)', r2['wins'] == [0, 1] and r2['mode'] == 1 and
          [(c['x'], c['y']) for c in r2['c']] == [(10, 23), (69, 22)], str(r2))
    check('the second won by the other: 1 - 1, round 3', ts[-1]['wins'] == [1, 1] and ts[-1]['round'] == 3,
          str(ts[-1]['wins']))
    out = run('seed 1\nhumans 2\nriders 0\nset ROUNDS 1\nnew\ngo\ncycle 0 2 10 3\nt 1\nt 80\n')
    check('the match won (-r 1): the end, no next round', last(out)['mode'] == 4 and last(out)['round'] == 1)

    # the computer
    box = 'seed 1\nhumans 1\nriders 1\nnew\n' + ''.join('block %d 5\nblock %d 9\n' % (x, x) for x in range(20, 31)) + \
        ''.join('block 20 %d\nblock 30 %d\n' % (y, y) for y in range(5, 10))
    out = run(box + 'open 25 7 1000\nopen 25 7 10\nopen 2 2 100000\n')
    o = [int(p[1]) for p in squares(out, 'O')]
    check('its count of the room: 27 in a 9x3 box, 10 when it looks no farther, the rest', o[0] == 27 and o[1] == 10
          and o[2] == 78 * 44 - 2 - 28 - 27, str(o))
    # a corridor up (x 60, y 29 to 10); at its top a wall, a pocket of twelve to the left, the arena to the right
    pocket = 'seed 4\nhumans 1\nriders 1\nlevel %d\nnew\ngo\ncycle 0 75 40 0\n' + \
        ''.join('block 59 %d\nblock 61 %d\n' % (y, y) for y in range(10, 30)) + \
        ''.join('block %d 6\n' % x for x in range(55, 61)) + ''.join('block 55 %d\n' % y for y in range(6, 11)) + \
        ''.join('block %d 10\n' % x for x in range(55, 59)) + 'block 60 6\nblock 60 7\nblock 60 8\n' + \
        'cycle 1 60 28 0\nt 25\n'
    for lv in (2, 3):
        ts = [o for o in run(pocket % lv) if isinstance(o, dict)]
        path = [(o['c'][1]['x'], o['c'][1]['y']) for o in ts]
        check('level %d: at the corridor\'s top, the open way, not the pocket of twelve' % lv,
              ts[-1]['c'][1]['alive'] == 1 and any(x > 61 for x, y in path), str(path[14:20]))
    ts = [o for o in run('seed 5\nhumans 1\nriders 1\nlevel 1\nnew\ngo\ncycle 0 75 40 0\ncycle 1 40 2 3\nt 60\n')
          if isinstance(o, dict)]
    check('level 1: at a wall, a turn - it rides on', ts[-1]['c'][1]['alive'] == 1, str(ts[-1]['c'][1]))
    for lo, hi in ((1, 2), (2, 3)):
        w = [0, 0]
        for seed in range(1, 7):
            st = last(run('seed %d\nhumans 0\nriders 2\nset ROUNDS 3\nnew\nset RL[0] %d\nset RL[1] %d\ngo\nt 2500\n' %
                          (seed, lo, hi)))
            w[0] += st['wins'][0]
            w[1] += st['wins'][1]
        check('level %d against level %d: the higher wins twice as many rounds or more' % (hi, lo), w[1] >= 2 * w[0],
              '%d : %d' % tuple(w))
    print('%d checks, %d failed' % (len(results), results.count(False)))
    return 0 if all(results) else 1


if __name__ == '__main__':
    sys.exit(main())
