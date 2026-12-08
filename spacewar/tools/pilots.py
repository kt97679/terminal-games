#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""pilots.py - the computer pilot's levels against each other: spacewar.sh's test mode (SPACEWAR_TEST=3, no
display) flies both ships, the score shown after every game (the test word's 040), for so many games; each pairing
is flown both ways round (the Needle and the Wedge differ), in parallel. A game is won by the ship that survives;
"both" - both survived (out of torpedoes), "none" - both destroyed.

    python3 spacewar/tools/pilots.py [--games 10] [--pairs 5:1,5:3,3:1,4:2,3:3] [--switches 5] [--set FTOL:3=120]
"""
import argparse
import concurrent.futures
import os
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))


def games(needle, wedge, n, switches, seed, sets=()):
    script = ['s %o' % switches, 't 40', 'n %d' % needle, 'w %d' % wedge, 'r %d' % seed] + list(sets) + \
        ['f 200000 0'] + ['c'] * n
    r = subprocess.run(['bash', os.path.join(HERE, '..', 'spacewar.sh')], input='\n'.join(script) + '\n',
                       capture_output=True, text=True, env=dict(os.environ, SPACEWAR_TEST='3'))
    out, last = [], (0, 0)
    for line in r.stdout.splitlines():
        if line.startswith('H '):
            a, b = (int(x, 8) for x in line.split()[1:3])
            out.append((a - last[0], b - last[1]))
            last = (a, b)
    return out[:n]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--games', type=int, default=10, help='games each way round')
    ap.add_argument('--pairs', default='5:1,5:3,4:2,3:1,3:3,2:1')
    ap.add_argument('--switches', default='')
    ap.add_argument('--set', default='', help="a level's settings changed, e.g. FTOL:3=120,STAR:3=3")
    a = ap.parse_args()
    ss = 0
    for c in a.switches:
        ss |= 1 << (6 - int(c))
    pairs = [tuple(int(x) for x in p.split(':')) for p in a.pairs.split(',')]
    sets = ['v LV_%s %s %s' % (x.split(':')[0], *x.split(':')[1].split('=')) for x in a.set.split(',') if x]
    jobs = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=os.cpu_count() or 2) as ex:
        for k, (x, y) in enumerate(pairs):
            jobs[(x, y, 0)] = ex.submit(games, x, y, a.games, ss, 1000 + k, sets)   # x flies the Needle
            jobs[(x, y, 1)] = ex.submit(games, y, x, a.games, ss, 2000 + k, sets)   # x flies the Wedge
    print('%-7s %6s %6s %6s %6s' % ('levels', 'won', 'lost', 'both', 'none'))
    for x, y in pairs:
        won = lost = both = none = 0
        for side in (0, 1):
            for d in jobs[(x, y, side)].result():
                mine, theirs = (d[0], d[1]) if side == 0 else (d[1], d[0])
                if mine and theirs:
                    both += 1
                elif mine:
                    won += 1
                elif theirs:
                    lost += 1
                else:
                    none += 1
        print('%d vs %d %6d %6d %6d %6d' % (x, y, won, lost, both, none))


if __name__ == '__main__':
    main()
