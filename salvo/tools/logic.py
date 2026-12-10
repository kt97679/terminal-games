#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""logic.py - the rules of salvo.sh, scene by scene, with SALVO_TEST=1 (no terminal, no clock): the hills (their
heights, the guns each on a flat stretch in its own part of the range), the flight (farther with more charge, the
same both ways, the wind carrying it), the bursts (on the ground, on a gun; off the side: nothing), the crater (its
depth across), the guns destroyed within the blast, the turns, a round won, both guns
destroyed, the match won; the computer's aim (exact without its error; how many shots it needs at each level).

usage: logic.py
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.path.abspath(os.environ.get('SALVO_SH', os.path.join(HERE, '..', 'salvo.sh')))
results = []


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def run(script):
    r = subprocess.run(['bash', SH], input=script, capture_output=True, text=True, env=dict(os.environ, SALVO_TEST='1'))
    if r.stderr:
        print(r.stderr)
    out = []
    for ln in r.stdout.splitlines():
        p = ln.split()
        if p[0] == 'F':
            v = [int(x) for x in p if x.lstrip('-').isdigit()]
            out.append(dict(frame=v[0], mode=v[1], turn=v[2], wins=v[3:5], alive=v[5:7], guns=v[7:11], shell=v[11:13],
                            angle=v[13:15], charge=v[15:17], wind=v[17], shots=v[18:20]))
        else:
            out.append(p)
    return out


def sims(setup, shots):
    out = run(setup + ''.join('sim %d %d\n' % s for s in shots))
    return [int(p[1]) for p in out if isinstance(p, list) and p[0] == 'S']


def main():
    for seed in (1, 2, 3, 4):
        out = run('seed %d\nhumans 2\nnew\nf 1\n' % seed + ''.join('ground %d\n' % x for x in range(320)))
        g = [int(p[2]) for p in out if isinstance(p, list) and p[0] == 'G']
        st = out[0]
        x0, y0, x1, y1 = st['guns']
        check('seed %d: the hills 8 to 115 units high' % seed, min(g) >= 0 and max(g) <= 115, '%d..%d' % (min(g),
                                                                                                    max(g)))
        check('seed %d: the guns on flat stretches, in their parts of the range' % seed, 30 <= x0 < 90 and
              230 <= x1 < 290 and len(set(g[x0 - 6:x0 + 7])) == 1 and g[x0] == y0 and len(set(g[x1 - 6:x1 + 7])) == 1
              and g[x1] == y1)
    flat = 'humans 2\nflat 40\nwind 0\nturn %d\n'
    r = sims(flat % 0, [(45, c) for c in (30, 40, 50, 60)])
    check('more charge, farther (45 degrees, no wind)', r == sorted(r) and r[0] > 60, str(r))
    l = sims(flat % 0, [(30, 50), (45, 50), (60, 50)])
    rr = sims(flat % 1, [(30, 50), (45, 50), (60, 50)])
    check('the same shot from the right-hand gun lands as far the other way (within a unit)',
          all(abs((x - 60) - (260 - y)) <= 1 for x, y in zip(l, rr)), '%s %s' % (l, rr))
    check('45 degrees the farthest', l[1] > l[0] and l[1] > l[2])
    w = sims('humans 2\nflat 40\nwind 10\nturn 0\n', [(45, 50)])
    w2 = sims('humans 2\nflat 40\nwind -10\nturn 0\n', [(45, 50)])
    check('the wind carries the shell (with it farther, against it shorter)', w[0] > l[1] > w2[0], '%s %s %s' % (
        w2, l[1], w))
    off = sims(flat % 0, [(45, 100)])
    check('too far: off the side (-1)', off == [-1])
    out = run(flat % 0 + 'aim 45 100\nfire\nf 300\n')
    check('off the side: no burst, the other gun\'s turn', any(o['mode'] == 1 and o['turn'] == 1 for o in out) and
          not any(o['mode'] == 3 for o in out))
    # bursts, craters
    out = run(flat % 0 + 'aim 45 40\nfire\nf 200\n' + ''.join('ground %d\n' % x for x in range(100, 200)))
    fr = [o for o in out if isinstance(o, dict)]
    burst = next(o for o in fr if o['mode'] == 3)
    bx = burst['shell'][0]
    g = {int(p[1]): int(p[2]) for p in out if isinstance(p, list) and p[0] == 'G'}
    depth = [40 - g[bx + d] for d in range(-9, 10)]
    check('a burst on the ground: a crater 8 deep in the middle, a circle\'s profile', depth ==
          [0, 0, 4, 5, 6, 7, 8, 8, 8, 8, 8, 8, 8, 7, 6, 5, 4, 0, 0], str(depth))
    check('then the other gun\'s turn', fr[-1]['turn'] == 1 and fr[-1]['mode'] == 1)
    check('and the wind changed by up to 3 a turn', abs(fr[-1]['wind']) <= 3)
    shots = [(a, c) for a in range(35, 56, 2) for c in range(50, 80)]
    land = dict(zip(shots, sims(flat % 0, shots)))

    def blast_end(shot):
        out = run(flat % 0 + 'aim %d %d\nfire\nf 200\n' % shot)
        return next(o for o in out if isinstance(o, dict) and o['mode'] == 4) if any(
            isinstance(o, dict) and o['mode'] == 4 for o in out) else [o for o in out if isinstance(o, dict)][-1]

    hit = next(k for k, x in land.items() if 258 <= x <= 262)
    end = blast_end(hit)
    check('a hit: the other gun destroyed, the round won (1 : 0)', end['alive'] == [1, 0] and end['wins'] == [1, 0],
          str(end))
    near = next(k for k, x in land.items() if 250 <= x <= 252)
    end = blast_end(near)
    check('a burst on the ground 8 to 10 units short: within the blast and the gun\'s size, destroyed',
          end['alive'] == [1, 0], str(land[near]))
    far = next(k for k, x in land.items() if 240 <= x <= 248)
    end = blast_end(far)
    check('12 or more units short: both guns stand', end['alive'] == [1, 1], str(land[far]))
    end = blast_end((90, 5))
    check('a shot straight up at its own feet: its own gun destroyed, the round to the other', end['alive'] ==
          [0, 1] and end['wins'] == [0, 1])
    out = run(flat % 0 + 'set SHOTS[0] 19\nset SHOTS[1] 20\naim 45 100\nfire\nf 200\n')
    end = next((o for o in out if isinstance(o, dict) and o['mode'] == 4), None)
    check('forty shots and neither gun hit: a stalemate, the round again, no one\'s win', end and end['wins'] == [0, 0]
          and end['alive'] == [1, 1])
    # rounds, the match
    out = run('seed 5\nhumans 0\nlevel 3\nnew\nf 30000\n')
    fr = [o for o in out if isinstance(o, dict)]
    check('the computer against itself: a match to 3 wins, then over (mode 5)', fr[-1]['mode'] == 5 and
          max(fr[-1]['wins']) == 3, str(fr[-1]['wins']))
    rounds = [i for i in range(1, len(fr)) if fr[i]['mode'] == 1 and fr[i - 1]['mode'] == 4]
    ok = all(fr[i]['turn'] == (0 if fr[i - 1]['alive'][0] == 0 else 1) for i in rounds if 0 in fr[i - 1]['alive'])
    check('a new round begun by the loser of the last', ok and len(rounds) >= 2)
    # the computer's aim
    tries = {}
    for lv in (1, 2, 3):
        n = []
        for seed in range(1, 13):
            o = run('seed %d\nhumans 0\nlevel %d\nnew\nf 6000\n' % (seed, lv))
            end = next((x for x in o if isinstance(x, dict) and x['mode'] == 4), None)
            if end:
                n.append(sum(end['shots']))
        tries[lv] = sum(n) / len(n)
    check('the computer\'s shots to the first hit (both guns): fewer the higher the level', tries[1] > tries[2] >
          tries[3] > 1.2, ' '.join('%d: %.1f' % kv for kv in tries.items()))
    print('%d checks, %d failed' % (len(results), results.count(False)))
    return 0 if all(results) else 1


if __name__ == '__main__':
    sys.exit(main())
