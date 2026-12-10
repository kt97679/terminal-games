#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""logic.py - the rules of lander.sh, scene by scene, with LANDER_TEST=1 (no terminal, no clock): the ranges (four
pads, x5 to x2, flat, their widths; the ground joined round the world), gravity at each level, a notch of throttle
and its fuel, turning (a step a press, not faster than every other frame), thrust along the heading, the world
wrapping round, the ceiling; touchdowns - fine and hard landings (the points, the fuel back, at rest on the pad),
crashes (too fast down or across, tilted, off the pad: the fuel lost, the sparks), the next range after the wait,
the game over when the fuel is gone; the engine dead without fuel; the zoom in near the ground and out again.

usage: logic.py
"""
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.path.abspath(os.environ.get('LANDER_SH', os.path.join(HERE, '..', 'lander.sh')))
F = 4096
results = []


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def run(script):
    r = subprocess.run(['bash', SH], input='size 80x24\n' + script, capture_output=True, text=True,
                       env=dict(os.environ, LANDER_TEST='1'))
    if r.stderr:
        print(r.stderr)
    out = []
    for ln in r.stdout.splitlines():
        p = ln.split()
        if p[0] == 'F':
            out.append(dict(frame=int(p[1]), mode=int(p[2]), score=int(p[3]), fuel=int(p[4]), landed=int(p[5]),
                            x=int(p[7]), y=int(p[8]), vx=int(p[9]), vy=int(p[10]), a=int(p[11]), thr=int(p[12]),
                            zoom=int(p[14]), x0=int(p[15]), y0=int(p[16]), sparks=int(p[19])))
        else:
            out.append(ln)
    return out


def scene(setup, frames, keys=''):
    return run(setup + '\nf %d %s\n' % (frames, keys))


def main():
    # the ranges
    for seed in (1, 2, 3, 4, 5, 6):
        out = run('seed %d\nnew\nf 1\n' % seed + ''.join('ground %d\n' % x for x in range(640)))
        g = [int(ln.split()[2]) for ln in out if isinstance(ln, str) and ln.startswith('G')]
        check('seed %d: the ground everywhere, 6 to 105 units up' % seed, len(g) == 640 and min(g) >= 1 and
              max(g) <= 110, '%d..%d' % (min(g), max(g)))
        steps = max(abs(g[i] - g[(i + 1) % 640]) for i in range(640))
        check('seed %d: no cliffs (at most 3 units a unit), joined round the world' % seed, steps <= 3, str(steps))
    # gravity, thrust, fuel
    for lv, g in ((1, 3), (2, 4), (3, 5), (4, 6)):
        out = scene('level %d\nflat 5\nset MODE 1\nset FUEL 12000\nlander 100 100 0 0 0' % lv, 10)
        check('level %d: gravity %d a frame per frame' % (lv, g), [o['vy'] for o in out] == [-g * (i + 1)
                                                                                           for i in range(10)])
    out = scene('flat 5\nset MODE 1\nset FUEL 12000\nlander 100 100 0 0 0', 8, 'u')
    check('up: a notch a frame, 8 at most', [o['thr'] for o in out] == [1, 2, 3, 4, 5, 6, 7, 8])
    check('a notch burns an eighth of a unit a frame', [12000 - o['fuel'] for o in out][-1] == sum(range(1, 9)))
    out = scene('flat 5\nset MODE 1\nset FUEL 12000\nset THR 8\nlander 100 100 0 0 0', 3)
    check('full throttle upright: 11 up, less the gravity of level 2', out[-1]['vy'] == 3 * (11 - 4), str(out[-1]))
    out = scene('flat 5\nset MODE 1\nset FUEL 12000\nset THR 8\nlander 100 100 0 0 6', 3)
    check('full throttle turned right through 90 degrees: 11 across', out[-1]['vx'] == 33 and out[-1]['vy'] == -12)
    out = scene('flat 5\nset MODE 1\nset FUEL 12000\nset THR 5\nlander 100 100 0 0 0', 3, 'o')
    check('Space: the engine off', out[0]['thr'] == 0)
    out = scene('flat 5\nset MODE 1\nset FUEL 3\nset THR 8\nlander 100 100 0 0 0', 3)
    check('no fuel, no thrust: the engine dies', [o['thr'] for o in out] == [8, 0, 0] and out[-1]['fuel'] == 0)
    out = scene('flat 5\nset MODE 1\nset FUEL 12000\nlander 100 100 0 0 0', 8, 'r')
    check('turning: a step every other frame', [o['a'] for o in out] == [1, 1, 2, 2, 3, 3, 4, 4])
    out = scene('flat 5\nset MODE 1\nset FUEL 12000\nlander 100 100 0 0 0', 3, 'l')
    check('left: the other way round (23, 22)', [o['a'] for o in out] == [23, 23, 22])
    out = scene('flat 5\nset MODE 1\nset FUEL 12000\nlander 639 100 8192 0 0', 2)
    check('the world wraps round', out[-1]['x'] == 3, str(out[-1]['x']))
    out = scene('flat 5\nset MODE 1\nset FUEL 12000\nset THR 8\nlander 100 174 0 4000 0', 2)
    check('the ceiling at 175 units: no higher, the climb stopped', out[-1]['y'] == 175 and out[-1]['vy'] <= 7)
    # touchdowns
    out = scene('flat 30\nset MODE 1\nset FUEL 4000\nlander 305 35 0 -200 0', 20)
    land = next(o for o in out if o['mode'] == 2)
    check('a fine landing on the x5 pad: 250 points, 50 units of fuel back', land['landed'] == 1 and
          land['score'] == 250 and land['fuel'] == 4400)
    check('at rest on the pad, the feet on it', land['vx'] == land['vy'] == 0 and land['y'] == 34)
    out = scene('flat 30\nset MODE 1\nset FUEL 4000\nlander 305 40 0 -400 0', 80)
    land = next(o for o in out if o['mode'] == 2)
    check('a hard landing: 15 times the figure, no fuel back', land['landed'] == 2 and land['score'] == 75 and
          land['fuel'] == 4000)
    for name, setup in (('too fast down', 'lander 305 40 0 -900 0'), ('tilted a step', 'lander 305 40 0 -200 1'),
                        ('across too fast', 'lander 305 40 450 -200 0'), ('off the pad', 'lander 330 40 0 -200 0'),
                        ('a foot off the pad\'s edge', 'lander 302 40 0 -200 0')):
        out = scene('flat 30\nset MODE 1\nset FUEL 4000\n' + setup, 120)
        land = next((o for o in out if o['mode'] == 2), None)
        check('a crash, %s: 150 units of fuel lost, sparks' % name, land and land['landed'] == 3 and
              land['fuel'] == 2800 and land['sparks'] == 24 and land['score'] == 0, str(land))
    out = scene('flat 30\nset MODE 1\nset FUEL 4000\nlander 305 35 0 -200 0', 130)
    i = next(i for i, o in enumerate(out) if o['mode'] == 2)
    nxt = next((j for j in range(i, len(out)) if out[j]['mode'] == 1), None)
    check('3.5 s later the next range, the lander at the top, drifting right',
          nxt is not None and nxt - i == 105 and out[nxt]['y'] >= 147 and out[nxt]['vx'] == 1500, str(nxt and nxt - i))
    out = scene('flat 30\nset MODE 1\nset FUEL 600\nlander 305 40 0 -900 0', 130)
    check('the fuel gone in a crash: the game over', out[-1]['mode'] == 3 and out[-1]['fuel'] == 0)
    # the zoom
    out = scene('flat 30\nset MODE 1\nset FUEL 12000\nlander 100 70 0 -200 0', 200)
    z = [o['zoom'] for o in out]
    alt_in = next((o['y'] - 30 for o in out if o['zoom']), None)
    check('zoomed in under 26 units above the ground', alt_in is not None and 24 <= alt_in <= 26, str(alt_in))
    out = scene('flat 30\nset MODE 1\nset FUEL 12000\nset ZOOM 1\nlander 100 50 0 1000 0', 100)
    alt_out = next((o['y'] - 30 for o in out if not o['zoom']), None)
    check('and out again above 34', alt_out is not None and 34 <= alt_out <= 36, str(alt_out))
    print('%d checks, %d failed' % (len(results), results.count(False)))
    return 0 if all(results) else 1


if __name__ == '__main__':
    sys.exit(main())
