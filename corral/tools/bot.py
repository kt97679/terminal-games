#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""bot.py - a simulated player: corral.sh played in a pseudo-terminal through its keys, the bot seeing only the
screen (the dots and their colours, the top line with CORRAL_STATS=1). It claims the field in strips round a
spiral: from a corner of the open field along its side so far (clear of the tangle), then a line across to the far
side; the next strip begins at the corner where that one ended. Every third line is drawn slow. It reports each claim,
each life lost and why, each level, the game's end; and checks as it goes that the marker does what the keys say,
and that each claim's percentage is the one the strip should give.

usage: bot.py [--secs N] [--seed N] [--lives N] [--show] [--cast FILE]
    --secs N     stop after N seconds (default 300) or at the game's end
    --lives N    a game of N lives (not 3), to see later levels
    --show       the game on this terminal as the bot plays it (at least 100x24)
    --cast FILE  an asciicast v2 recording of it (asciinema play FILE)
"""
import argparse
import codecs
import json
import os
import re
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal  # noqa: E402

SH = os.path.abspath(os.environ.get('CORRAL_SH', os.path.join(HERE, '..', 'corral.sh')))
GW, GH, AREA = 160, 92, 158 * 90
DOT = (1, 8, 2, 16, 4, 32, 64, 128)
TANGLE = ('brightmagenta', 'brightgreen', 'brightcyan')
SPARK = ('brightbrown',)
STATS = re.compile(r'SCORE (\d+) +LIVES (\d+) +LEVEL (\d+) +(\d+)% of 75%  BEST (\d+)(  SLOW)?  F(\d+) d(\d) k(\d) '
                   r'n(\d+) f(-?\d+) x(\d+) y(\d+)')

ap = argparse.ArgumentParser()
ap.add_argument('--secs', type=float, default=300)
ap.add_argument('--seed', type=int, default=11)
ap.add_argument('--lives', type=int, default=3)
ap.add_argument('--show', action='store_true')
ap.add_argument('--cast')
args = ap.parse_args()

if args.show:
    cols, rows = os.get_terminal_size()
    if cols < 100 or rows < 24:
        sys.exit('--show needs a terminal of at least 100x24 (the top line must hold the numbers)')
else:
    cols, rows = 120, 30
S = 2 if cols >= 160 and rows >= 47 else 1
FR0, FC0 = 1 + (rows - 1 - 23 * S) // 2, (cols - 80 * S) // 2      # the field's first row and column on the screen
home = tempfile.mkdtemp(prefix='corral-bot-')
cmd = ['bash', SH, '-s', str(args.seed)]
if args.lives != 3:                              # the game with LIVES0 changed, nothing else
    wrapper = os.path.join(home, 'lives.sh')
    open(wrapper, 'w').write('f=$1; shift; source <(head -n -1 "$f"); LIVES0=%d; main "$@"\n' % args.lives)
    cmd = ['bash', wrapper] + cmd[1:]
t = Terminal(cmd, tag='co-bot', cols=cols, rows=rows, env={'CORRAL_STATS': '1', 'HOME': home})
t0 = time.time()
shown = 0
log = []
problems = []
cast = []
dec = codecs.getincrementaldecoder('utf-8')('replace')


def note(s):
    line = '%6.1fs  %s' % (time.time() - t0, s)
    log.append(line)
    if not args.show:
        print(line, flush=True)


def pump(secs=0.02):
    global shown
    t.pump(secs)
    if len(t.raw) > shown:
        new = bytes(t.raw[shown:])
        shown = len(t.raw)
        if args.show:
            os.write(1, new)
        if args.cast:
            cast.append((time.time() - t0, dec.decode(new)))


def run(secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        pump()


def stat():
    m = STATS.search(t.lines()[0])
    if not m:
        return None
    g = m.groups()
    return dict(score=int(g[0]), lives=int(g[1]), level=int(g[2]), pct=int(g[3]), slow=bool(g[5]), frame=int(g[6]),
                d=int(g[7]), k=int(g[8]), n=int(g[9]), fuse=int(g[10]), x=int(g[11]), y=int(g[12]))


def wait(cond, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        pump()
        st = stat()
        if st and cond(st):
            return st
    return stat()


def seen(colours):
    """the field's dots drawn in those colours: (x, y) in the field's dots"""
    out = []
    for r in range(23 * S):
        line = t.screen.buffer[FR0 + r]
        for c in range(80 * S):
            ch = line[FC0 + c]
            if ch.fg in colours and 0x2800 < ord(ch.data[0]) <= 0x28ff:
                v = ord(ch.data[0]) - 0x2800
                for k in range(8):
                    if v & DOT[k]:
                        out.append(((2 * c + (k & 1)) // S, (4 * r + (k >> 1)) // S))
    return out


def send(key):
    t.send(key)
    pump(0.01)


KEY = {'up': 'w', 'down': 's', 'left': 'a', 'right': 'd'}
DIRN = {'up': 1, 'right': 2, 'down': 3, 'left': 4}


def strips(R, x, y, tangle, sparks):
    """the strips that can be claimed from the corner (x, y) of the open field R, clear of the tangle (the more so
    the longer the line) and of sparks near the corner: (area, thickness, first way, second way, the open field
    after)"""
    x0, y0, x1, y1 = R
    if tangle:
        tx0, ty0 = min(p[0] for p in tangle), min(p[1] for p in tangle)
        tx1, ty1 = max(p[0] for p in tangle), max(p[1] for p in tangle)
    else:
        tx0, ty0, tx1, ty1 = x0 + (x1 - x0) // 2, y0 + (y1 - y0) // 2, x0 + (x1 - x0) // 2, y0 + (y1 - y0) // 2
    out = []
    horiz_in = 'right' if x == x0 else 'left'
    vert_in = 'down' if y == y0 else 'up'
    # a strip along the horizontal side the corner is on: in vertically, across horizontally
    room = (ty0 - y0) if y == y0 else (y1 - ty1)
    th = min(24, room - 8 - (x1 - x0) // 8, (y1 - y0) // 2)
    near = [p for p in sparks if abs(p[0] - x) <= 2 and abs(p[1] - y) <= th + 20]      # on the side it runs along
    if th >= 3 and not near:
        after = (x0, y0 + th, x1, y1) if y == y0 else (x0, y0, x1, y1 - th)
        out.append((th * (x1 - x0), th, vert_in, horiz_in, after))
    room = (tx0 - x0) if x == x0 else (x1 - tx1)
    th = min(24, room - 8 - (y1 - y0) // 8, (x1 - x0) // 2)
    near = [p for p in sparks if abs(p[1] - y) <= 2 and abs(p[0] - x) <= th + 20]
    if th >= 3 and not near:
        after = (x0 + th, y0, x1, y1) if x == x0 else (x0, y0, x1 - th, y1)
        out.append((th * (y1 - y0), th, horiz_in, vert_in, after))
    return sorted(out, reverse=True)


def open_pct(R):
    x0, y0, x1, y1 = R
    return (AREA - (x1 - x0 - 1) * (y1 - y0 - 1)) * 100 // AREA


# ---- the game -------------------------------------------------------------------------------------------
run(1.0)
if 'C O R R A L' not in '\n'.join(t.lines()):
    problems.append('no title screen')
send(' ')
st = wait(lambda s: s['lives'] == args.lives, 3)
note('a game: lives %d, level %d, the marker at %d,%d' % (st['lives'], st['level'], st['x'], st['y']))
R = (0, 0, GW - 1, GH - 1)
level, lives, claims, lines, deaths = 1, args.lives, 0, 0, {}
levels_done = []
slow_lines = 0
while t.alive and time.time() - t0 < args.secs:
    st = stat()
    if st is None:
        pump()
        continue
    if st['lives'] < lives:                      # a life lost while the bot was between lines
        deaths['a spark'] = deaths.get('a spark', 0) + 1
        lives = st['lives']
        note('a life lost (a spark, at a corner), %d left' % lives)
    if 'G A M E   O V E R' in '\n'.join(t.lines()):
        note('game over: score %d, level %d' % (st['score'], st['level']))
        break
    if st['level'] != level:                     # a new level: the field afresh, the marker at the bottom middle
        level, R = st['level'], (0, 0, GW - 1, GH - 1)
        note('level %d begins' % level)
        st = wait(lambda s: s['y'] == GH - 1 and s['x'] == GW // 2, 5)
    x, y = st['x'], st['y']
    corners = [(R[0], R[1]), (R[2], R[1]), (R[0], R[3]), (R[2], R[3])]
    if (x, y) not in corners:                    # to the nearer corner along the edge it is on
        if y in (R[1], R[3]):
            way = 'left' if x - R[0] <= R[2] - x else 'right'
        else:
            way = 'up' if y - R[1] <= R[3] - y else 'down'
        send(KEY[way])
        st = wait(lambda s: (s['x'], s['y']) in corners or s['lives'] < lives or s['level'] != level, 6)
        if st['lives'] < lives:
            continue
        if (st['x'], st['y']) not in corners:
            problems.append('the marker sent %s from %d,%d stopped at %d,%d, not a corner of %s'
                            % (way, x, y, st['x'], st['y'], R))
            note(problems[-1])
            R = (0, 0, GW - 1, GH - 1) if not claims else R
            send(' ')
            run(0.5)
        continue
    options = strips(R, x, y, seen(TANGLE), seen(SPARK))
    if not options:                              # the tangle too near both sides, or sparks: wait for them to move
        run(0.1)
        continue
    area, th, way1, way2, after = options[0]
    slow = (lines % 3 == 2)
    if slow != st['slow']:
        send('z')
        run(0.1)
    lines += 1
    slow_lines += slow
    before = stat()
    send(KEY[way1])                              # (from a corner both ways in run along edges: this is along one)
    target = {'up': y - th, 'down': y + th, 'left': x - th, 'right': x + th}[way1]
    axis = 'y' if way1 in ('up', 'down') else 'x'
    st = wait(lambda s: s['lives'] < lives or (s[axis] <= target if way1 in ('up', 'left') else s[axis] >= target), 4)
    start = (st['x'], st['y'])
    if st['lives'] == lives:
        send(KEY[way2])                          # off the edge, across the field
        st = wait(lambda s: s['n'] > 1 or s['lives'] < lives, 1)
        if st['n'] <= 1 and st['lives'] == lives:
            problems.append('sent %s off the edge at %d,%d: no line drawn' % (way2, start[0], start[1]))
            note(problems[-1])
        st = wait(lambda s: s['n'] == 0 or s['lives'] < lives, 12)
    if st['lives'] < lives:                      # a life lost: why (as the bot saw it)
        why = 'the fuse' if st['fuse'] > 0 else 'the tangle' if st['n'] > 0 else 'a spark'
        deaths[why] = deaths.get(why, 0) + 1
        lives = st['lives']
        note('a life lost (%s), %d left; the line was %d dots long' % (why, lives, st['n']))
        if lives == 0:
            run(2.5)
            continue
        if why != 'a spark':
            st = wait(lambda s: s['n'] == 0 and (s['x'], s['y']) == start, 4)
            if (st['x'], st['y']) != start:
                problems.append('after a life lost the marker at %d,%d, not back where its line left the edge, %d,%d'
                                % (st['x'], st['y'], start[0], start[1]))
                note(problems[-1])
        continue
    if st['n'] != 0:
        problems.append('a line not finished in 12 s')
        note(problems[-1])
        break
    run(0.05)
    st = stat()
    claims += 1
    # the open field after: the strip claimed, unless the tangle was in it (then the strip is what is left)
    x0, y0, x1, y1 = R
    ax0, ay0, ax1, ay1 = after
    if way2 in ('left', 'right'):                # the line ran across at the marker's row
        ly = st['y']
        after = (x0, ly, x1, y1) if y == y0 else (x0, y0, x1, ly)
        strip = (x0, y0, x1, ly) if y == y0 else (x0, ly, x1, y1)
    else:
        lx = st['x']
        after = (lx, y0, x1, y1) if x == x0 else (x0, y0, lx, y1)
        strip = (x0, y0, lx, y1) if x == x0 else (lx, y0, x1, y1)
    if st['level'] != level or st['pct'] >= 75:
        R = after
    elif abs(open_pct(after) - st['pct']) <= 1:
        R = after
    elif abs(open_pct(strip) - st['pct']) <= 1:
        problems.append('a claim took the far side (the tangle was in the strip, as the bot misjudged it)')
        R = strip
    else:
        problems.append('a claim of %d%%: neither side of the line (%s or %s)' % (st['pct'], after, strip))
        note(problems[-1])
        R = after
    gained = st['score'] - before['score']
    note('claim %d (%s): %d%% now, +%d points%s' % (claims, 'slow' if slow else 'fast', st['pct'], gained,
         '' if st['level'] == level else ', the level done'))
    if st['pct'] >= 75 or st['level'] != level:
        levels_done.append((level, st['pct'], st['score']))
        st = wait(lambda s: s['level'] != level or s['lives'] < lives, 5)

st = stat()
lines_seen = '\n'.join(t.lines())
note('stopped: score %s, level %s, lives %s' % (st and st['score'], st and st['level'], st and st['lives']))
for e in t.errors():
    problems.append('shell error: ' + e)
t.send('\x1b')
end = time.time() + 2
while time.time() < end and t.alive:
    pump(0.05)
if args.show:
    os.write(1, b'\n')
print('---- the screen at the end ----')
print(lines_seen)
print('---- summary ----')
print('played %.0f s: %d lines (%d slow), %d claims, levels done %s, lives lost %s' %
      (time.time() - t0, lines, slow_lines, claims, levels_done, deaths or 'none'))
print('problems: %s' % (problems or 'none'))
if args.cast:
    with open(args.cast, 'w') as f:
        f.write(json.dumps({'version': 2, 'width': cols, 'height': rows, 'timestamp': int(t0),
                            'title': 'corral.sh played by bot.py'}) + '\n')
        for ts, data in cast:
            if data:
                f.write(json.dumps([round(ts, 3), 'o', data]) + '\n')
t.cleanup()
sys.exit(1 if problems else 0)
