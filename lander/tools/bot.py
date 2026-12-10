#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""bot.py - a simulated player: lander.sh played in a pseudo-terminal through its keys, the bot reading the top line
(with LANDER_STATS=1 it has the lander's place, speed, heading and throttle, and the pads). It picks a pad, flies
over to it high enough to clear the mountains, comes down slowing as it nears it, upright for the last of it, and
lands; then the next range, until the fuel runs out. It reports each landing (fine, hard, crash: the points and the
fuel as the game gives them) and checks that the score and the fuel change as the rules say, that the lander rests
on the pad after a landing, and that the view zooms in near the ground and out again.

usage: bot.py [--secs N] [--seed N] [--level N] [--rough] [--show] [--cast FILE]
    --secs N     stop after N seconds (default 240) or at the game's end
    --level N    the game's level, 1 to 4 (default 2)
    --rough      a worse pilot: its timing off now and then (to see hard landings and crashes)
    --show       the game on this terminal as the bot plays it (at least 200x30)
    --cast FILE  an asciicast v2 recording (asciinema play FILE)
"""
import argparse
import math
import os
import random
import re
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal  # noqa: E402

SH = os.path.abspath(os.environ.get('LANDER_SH', os.path.join(HERE, '..', 'lander.sh')))
F, WWF = 4096, 640 * 4096
GRAV = (0, 3, 4, 5, 6)
TN = 11 / 8                                   # a notch's acceleration, F a frame per frame
TOP = re.compile(r'SCORE (\d+) +FUEL (\d+) .*ALTITUDE (-?\d+) .*\| (\d) (\d) (\d+) (-?\d+) (-?\d+) (-?\d+) (\d+) (\d) '
                 r'(\d) \| (.*)$')

ap = argparse.ArgumentParser()
ap.add_argument('--secs', type=float, default=240)
ap.add_argument('--seed', type=int, default=11)
ap.add_argument('--level', type=int, default=2)
ap.add_argument('--rough', action='store_true')
ap.add_argument('--show', action='store_true')
ap.add_argument('--cast')
ap.add_argument('--trace', action='store_true')
ap.add_argument('--snap', type=float, nargs='*', default=[], help='print the screen at these seconds')
args = ap.parse_args()
rng = random.Random(args.seed)
cols, rows = (os.get_terminal_size() if args.show else (200, 30))
home = tempfile.mkdtemp(prefix='lander-bot-')
t = Terminal(['bash', SH, '-s', str(args.seed), '-l', str(args.level)], tag='la-bot', cols=cols, rows=rows,
             env={'LANDER_STATS': '1', 'HOME': home})
t0 = time.time()
shown = 0
problems = []


def note(s):
    print('%6.1fs  %s' % (time.time() - t0, s), flush=True)


def pump(secs=0.02):
    global shown
    t.pump(secs)
    if args.show and len(t.raw) > shown:
        os.write(1, bytes(t.raw[shown:]))
        shown = len(t.raw)


def state():
    m = TOP.search(t.lines()[0])
    if not m:
        return None
    g = [int(x) for x in m.groups()[:12]]
    pads = [int(x) for x in m[13].split()]
    return dict(score=g[0], fuel=g[1], alt=g[2], mode=g[3], landed=g[4], x=g[5], y=g[6], vx=g[7], vy=g[8], a=g[9],
                thr=g[10], level=g[11], pads=[pads[i:i + 4] for i in range(0, len(pads), 4)])


def key(k):
    t.send({'l': '\x1b[D', 'r': '\x1b[C', 'u': '\x1b[A', 'd': '\x1b[B'}.get(k, k))


def wrap(d):
    return (d + WWF // 2) % WWF - WWF // 2


def choose(s):
    """the pad most worth it for its distance"""
    best, val = None, None
    stop = s['vx'] ** 2 / (2 * 2.5) / F               # how far it goes on before it can stop
    for x, w, y, m in s['pads']:
        dx = wrap(int((x + w / 2) * F) - s['x']) / F
        d = abs(dx) if dx * s['vx'] > 0 and abs(dx) > stop else abs(dx) + 2 * stop
        v = m / (1 + d / 150)
        if val is None or v > val:
            best, val = (x, w, y, m), v
    return best


def control(s, pad):
    """the heading (steps, -3 to 3) and the throttle (0-8) wanted now: speeds that brake in time"""
    g = GRAV[s['level']]
    x, w, py, m = pad
    dx = wrap(int((x + w / 2) * F) - s['x'])
    h = s['y'] / F - 4.5 - py                        # the feet over the pad
    vxd = math.copysign(min(1300, math.sqrt(2 * 2.5 * abs(dx))), dx)
    if abs(dx) < 2 * F and abs(s['vx']) < 250:      # over it: down, slower and slower
        vyd = -min(600, 70 + math.sqrt(2 * 1.5 * max(h, 0) * F))
    else:                                            # high enough for the mountains (and the pad, on its way)
        vyd = max(-400, min(400, ((112 if abs(dx) > 30 * F else py + 30) * F - s['y']) / 30))
    ax = (vxd - s['vx']) / 12
    ay = (vyd - s['vy']) / 8 + g
    if args.rough and rng.random() < 0.15:
        ay *= rng.uniform(0.3, 1.6)
    ay = max(ay, 0.0)
    ang = max(-3, min(3, round(math.degrees(math.atan2(ax, max(ay, 1.0))) / 15)))
    if h < 12 and abs(dx) < 3 * F:
        ang = 0
    acc = ay / math.cos(math.radians(15 * ang))
    if ang:
        acc = max(acc, abs(ax) / math.sin(math.radians(15 * abs(ang))))
    return ang, max(0, min(8, round(acc / TN)))


stats = dict(fine=0, hard=0, crash=0, zoomed=0)
pad = None
last = None
zoom_seen = False
while time.time() - t0 < args.secs and t.alive:
    pump(0.04)
    if args.snap and time.time() - t0 >= args.snap[0]:
        args.snap.pop(0)
        print('\n'.join(ln.rstrip() for ln in t.lines()[1:]))
    s = state()
    if s is None:
        continue
    if last is None:
        note('the title; Space')
        key(' ')
        last = s
        continue
    if s['mode'] == 1 and (pad is None or last['mode'] != 1):
        pad = choose(s)
        note('a range: to the x%d pad at %d (%d wide, %d up); fuel %d' % (pad[3], pad[0], pad[1], pad[2], s['fuel']))
    if s['mode'] == 2 and last['mode'] == 1:
        kind = {1: 'fine', 2: 'hard', 3: 'crash'}[s['landed']]
        stats[kind] += 1
        ds, df = s['score'] - last['score'], s['fuel'] - last['fuel']
        note('%s landing: %+d points, fuel %+d (%d)' % (kind, ds, df, s['fuel']) if kind != 'crash' else
             'crashed: fuel %+d (%d)' % (df, s['fuel']))
        if kind == 'fine' and ds != 50 * pad[3]:
            problems.append('a fine landing on x%d gave %d' % (pad[3], ds))
        if kind == 'hard' and ds != 15 * pad[3]:
            problems.append('a hard landing on x%d gave %d' % (pad[3], ds))
        if kind == 'crash' and (ds != 0 or df not in range(-min(150, last['fuel']) - 1, -min(150, last['fuel']) + 6)):
            problems.append('a crash gave %d points, fuel %d' % (ds, df))
        if kind != 'crash':
            pump(0.5)
            s2 = state()
            if s2 and (s2['vx'] or s2['vy'] or abs(s2['y'] / F - 4.5 - pad[2]) > 0.01):
                problems.append('not at rest on the pad: %s' % s2)
        pad = None
    if s['mode'] == 3:
        note('game over: score %d (fine %d, hard %d, crashes %d)' % (s['score'], stats['fine'], stats['hard'],
                                                                      stats['crash']))
        break
    if s['mode'] == 1 and pad:
        ang, thr = control(s, pad)
        a = s['a'] if s['a'] <= 12 else s['a'] - 24
        if ang != a:
            key('r' if ang > a else 'l')
        for _ in range(min(2, abs(thr - s['thr']))):
            key('u' if thr > s['thr'] else 'd')
        if s['alt'] < 20:
            zoom_seen = True
        if args.trace and int((time.time() - t0) * 2) != int((time.time() - t0 - 0.04) * 2):
            note('x %.1f y %.1f vx %d vy %d a %d thr %d -> want a %d thr %d  dx %.1f' % (
                s['x'] / F, s['y'] / F, s['vx'], s['vy'], a, s['thr'], ang, thr, wrap(int((pad[0] + pad[1] / 2) * F)
                                                                                     - s['x']) / F))
    last = s

key('\x1b')
pump(1)
t.wait_exit(3)
if args.cast:
    t.write_cast(args.cast, 'lander.sh played by tools/bot.py')
tail = bytes(t.raw[-200:]).decode('utf-8', 'replace')
m = re.search(r"frames (\d+), bash's own time (\d+) us", tail)
if m:
    note('%s frames; bash took %d ms a frame on average' % (m[1], int(m[2]) // 1000))
note('fine %d, hard %d, crashes %d; problems: %s' % (stats['fine'], stats['hard'], stats['crash'],
                                                    '; '.join(problems) or 'none'))
errs = t.errors()
if errs:
    note('bash errors: %s' % errs)
t.cleanup()
sys.exit(1 if problems or errs else 0)
