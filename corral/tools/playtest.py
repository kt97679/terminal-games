#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - corral.sh as players meet it, in a pseudo-terminal: -h and wrong options, a terminal too small, the
field before a game with the title and the keys over it, the tangle moving, the pace (30 frames a second), Space to
start, the keys (a direction sending the marker that way and on, Space stopping it, the arrows both ways, with Shift,
H J K L; off the edge a line drawn by itself, turned, claiming a corner in blue; Z for slow lines, a slow claim in
red worth twice as much; Z held switching once), P to pause and go on, a game's end (the score, the best kept in
~/.corral, Space again), the terminal resized (each dot drawn as four on a large one), Esc, Ctrl-C, Ctrl-Z and fg,
the terminal as it was; and, without a terminal's timing, the screen against the frames: every cell's character and
colours.

usage: playtest.py      (needs pyte)

With CORRAL_STATS=1 the top line shows the frame, the direction taken (d1 up, 2 right, 3 down, 4 left, 0 none), the
lines' speed (k1 fast, 2 slow), the line's length, the fuse, the marker's place.
"""
import fcntl
import os
import re
import struct
import subprocess
import sys
import tempfile
import termios
import time

import pyte

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal  # noqa: E402

SH = os.path.abspath(os.environ.get('CORRAL_SH', os.path.join(HERE, '..', 'corral.sh')))
HOME = tempfile.mkdtemp(prefix='corral-home-')
ENV = {'CORRAL_STATS': '1', 'HOME': HOME}
results = []
errors = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.02)


def screen(t):
    return '\n'.join(l.rstrip() for l in t.lines())


def send(t, s, secs=0.3):
    os.write(t.fd, s.encode())
    run(t, secs)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-70s %s' % ('ok  ' if ok else 'FAIL', name, info))


def stat(t):
    """the top line's numbers"""
    m = re.search(r'SCORE (\d+) +LIVES (\d+) +LEVEL (\d+) +(\d+)% of 75%  BEST (\d+)(  SLOW)?()  F(\d+) d(\d) '
                  r'k(\d) n(\d+) f(-?\d+) x(\d+) y(\d+)', t.lines()[0])
    if not m:
        return None
    g = m.groups()
    return dict(score=int(g[0]), lives=int(g[1]), level=int(g[2]), pct=int(g[3]), best=int(g[4]),
                slow=g[5] is not None, frame=int(g[7]), d=int(g[8]), k=int(g[9]),
                n=int(g[10]), fuse=int(g[11]), x=int(g[12]), y=int(g[13]))


def until(t, cond, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.02)
        st = stat(t)
        if st and cond(st):
            return st
    return stat(t)


def dots(t, rows=None, cols=None):
    out = set()
    for y, l in enumerate(t.lines()):
        for x, c in enumerate(l):
            if 0x2801 <= ord(c) <= 0x28ff and (rows is None or y in rows) and (cols is None or x in cols):
                out.add((y, x))
    return out


def bgs(t, colour):
    return sum(1 for y in range(1, t.screen.lines) for x in range(t.screen.columns)
               if t.screen.buffer[y][x].bg == colour)


def ended(t, secs=3, status=True):
    """the game ended (with status 0, unless status is False: a Ctrl-C's signal), the terminal as it was"""
    end = time.time() + secs
    while time.time() < end and not os.path.exists(t.state_file + '.exit'):
        t.pump(0.05)
    run(t, 0.4)
    ok = os.path.exists(t.state_file + '.exit')
    same = ok and open(t.state_file + '.before').read() == open(t.state_file + '.after').read()
    return ok and (t.exit_code() == 0 or not status), same


def done(t):
    errors.extend(t.errors())
    t.cleanup()


def best_file(text=None):
    p = os.path.join(HOME, '.corral')
    if text is None:
        return open(p).read().strip() if os.path.exists(p) else None
    open(p, 'w').write(text)


# 1. -h, wrong options, a small terminal
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h prints the options and the keys', p.returncode == 0 and '-s seed' in p.stdout and
      'Z switches slow lines' in p.stdout)
for bad in (['-s', 'x'], ['-s', '1234567890'], ['-z'], ['-s'], ['-l']):
    p = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
    check('%s is refused' % ' '.join(bad), 'usage' in p.stdout)
for cols, rows in ((79, 24), (80, 23)):
    t = Terminal(['bash', SH], tag='co-small', cols=cols, rows=rows, env=ENV)
    t.wait_exit(5)
    check('a %dx%d terminal is refused' % (cols, rows), 'at least 80x24' in screen(t))
    done(t)

# 2. before a game, at 80x24: the field, the title and the keys over it; the best score from ~/.corral
best_file('4321\n')
t = Terminal(['bash', SH, '-s', '3'], tag='co', env=ENV)
run(t, 1.0)
s = screen(t)
lines = t.lines()
hint = '←↑→↓ go  Space stop  Z slow lines  P pause'
at = lines[11].find(hint)
check('the title, the keys, Space to play, centred', 'C O R R A L' in s and 'Space - play   Esc - the end' in s and
      at > 0 and abs(at - (80 - at - len(hint))) <= 1, lines[11].rstrip())
check('the top line in reverse video: the best score from ~/.corral', 'BEST 4321' in lines[0] and
      all((0, x) in t.reverse() for x in range(10)), lines[0][:60])
check('the field: its rim drawn round the whole terminal under the top line', lines[1][0] == '⡏' and
      lines[1][79] == '⢹' and lines[23][0] == '⣇' and lines[23][79] == '⣸' and
      all(lines[y][0] == '⡇' for y in range(14, 23)), (lines[1][0], lines[23][79]))
inner = dots(t, rows=range(2, 23), cols=range(1, 79))
run(t, 1.0)
check('the tangle moving in it', len(inner) > 3 and dots(t, rows=range(2, 23), cols=range(1, 79)) != inner, len(inner))
send(t, 'a', 0.3)
check('keys do nothing yet', 'C O R R A L' in screen(t))
done(t)

# 3. Space: a game; the keys (at 120x30, the field in the middle)
t = Terminal(['bash', SH, '-s', '3'], tag='co-k', cols=120, rows=30, env=ENV)
run(t, 1.0)
lines = t.lines()
check('a wider terminal: the field (80 x 23 characters) in the middle', lines[4][20] == '⡏' and
      lines[26][99] == '⣸' and lines[4][19] == ' ', (lines[4][18:22], lines[26][98:101]))
n0 = stat(t)['frame']
run(t, 3.0)
fps = (stat(t)['frame'] - n0) / 3.0
check('the pace: 30 frames a second', 28 <= fps <= 31, '%.1f' % fps)
send(t, ' ', 0.5)
st = stat(t)
check('Space: a game - three lives, level 1, the marker at the bottom middle, standing', st['lives'] == 3 and
      st['level'] == 1 and (st['x'], st['y'], st['d']) == (80, 91, 0) and 'C O R R A L' not in screen(t), st)
send(t, 'a', 0.4)
a = stat(t)
run(t, 0.4)
b = stat(t)
check('a: the marker goes left along the edge, and on (one press)', a['d'] == 4 and b['x'] < a['x'] < 80 and
      b['d'] == 4, (a['x'], b['x']))
send(t, ' ', 0.2)
c = stat(t)
run(t, 0.4)
check('Space: it stops', c['d'] == 0 and stat(t)['x'] == c['x'], c['x'])
for key, d, name in (('\x1b[C', 2, 'the right arrow'), ('\x1bOD', 4, 'the left arrow (application mode)'),
                     ('\x1b[1;2C', 2, 'Shift and the right arrow'), ('l', 2, 'L'), ('H', 4, 'H (a capital)')):
    x0 = stat(t)['x']
    send(t, key, 0.3)
    st = stat(t)
    check('%s: that way' % name, st['d'] == d and (st['x'] > x0 if d == 2 else st['x'] < x0), (x0, st['x']))
send(t, 'a', 0.1)
until(t, lambda s: s['x'] <= 16, 3)
send(t, ' ', 0.2)
x0 = stat(t)['x']
send(t, 'w', 0.25)
st = stat(t)
check('w: off the edge, drawing a line up, going on by itself', st['n'] > 3 and st['y'] < 88 and st['d'] == 1 and
      st['x'] == x0, st)
send(t, 'a', 0.1)
st = until(t, lambda s: s['n'] == 0, 2)
check('a: it turns, and reaching the edge the line claims the corner, blue', st['score'] > 0 and st['n'] == 0 and
      st['x'] == 0 and st['lives'] == 3 and bgs(t, 'blue') > 0, (st['score'], bgs(t, 'blue')))
check('... then stands (no further that way)', stat(t)['x'] == 0 and stat(t)['n'] == 0)
score = st['score']
send(t, 'z', 0.2)
check('Z: slow lines (SLOW on the top line)', 'SLOW' in t.lines()[0] and stat(t)['k'] == 2)
send(t, 'w', 0.3)
send(t, ' ', 0.1)
send(t, 'd', 0.5)
f = stat(t)
send(t, 's', 0.1)
st = until(t, lambda s: s['n'] == 0, 3)
check('a slow line: half the speed; its claim red, two points a dot', f['k'] == 2 and 4 <= f['x'] <= 12 and
      st['score'] > score and bgs(t, 'red') > 0 and st['lives'] == 3, (f['x'], st['score'] - score, bgs(t, 'red')))
send(t, 'zzzzzz', 0.3)
check('Z held (its repeats): slow lines off, once', 'SLOW' not in t.lines()[0] and stat(t)['k'] == 1)
send(t, 'z', 0.1)
check('Z again: on', 'SLOW' in t.lines()[0])

# 4. P pauses and goes on; Esc ends; the terminal as it was
send(t, 'p', 0.4)
s1 = screen(t)
run(t, 0.6)
check('P: paused, the message, nothing moves', 'paused - P goes on' in s1 and screen(t) == s1)
f1 = stat(t)['frame']
send(t, 'p', 0.6)
check('P again: on', 'paused' not in screen(t) and stat(t)['frame'] > f1)
send(t, '\x1b', 0.1)
ok, same = ended(t)
check('Esc: the end, the terminal as it was', ok and same)
check('the best score not lower than it was: ~/.corral as it was', best_file() == '4321', best_file())
done(t)

# 5. a ~/.corral with no number in it; a game's end (one life, a spark beside the marker): the message, the score
# kept, Space again
best_file('nonsense')
LAST = os.path.join(HOME, 'last.sh')
open(LAST, 'w').write(r"""
source <(head -n -1 "$1")
eval "first_$(declare -f new_game)"
new_game() {
    first_new_game
    ((LIVES = 1, SCORE = 777, BEST = 777, PENDING = 0, KX[0] = MX - 12, KY[0] = MY, KD[0] = 2, KH[0] = -1, KACC[0] = 0,
      KON[0] = 1))
}
main
""")
t = Terminal(['bash', LAST, SH, '-s', '3'], tag='co-over', cols=120, rows=30, env=ENV)
run(t, 1.0)
check('a ~/.corral with no number in it: the best 0', stat(t)['best'] == 0)
send(t, ' ', 0.3)
until(t, lambda s: s['lives'] == 0, 3)
run(t, 1.8)
s = screen(t)
st = stat(t)
check('the last life lost: GAME OVER, the score', 'G A M E   O V E R' in s and 'score 777' in s and st['lives'] == 0,
      st)
check('the best score written to ~/.corral', best_file() == '777', best_file())
check('Space not yet taken (a moment for the keys of the game to stop)', 'Space - again' not in s)
d0 = dots(t)
run(t, 2.0)
check('the tangle goes on; then Space for another game', dots(t) != d0 and 'Space - again   Esc - the end' in screen(t))
send(t, ' ', 0.15)
check('Space: another game', stat(t)['lives'] == 1 and 'G A M E' not in screen(t))
send(t, '\x03', 0.1)
ok, same = ended(t, status=False)
check('Ctrl-C: the end, the terminal as it was', ok and same)
done(t)

# 6. resized: the field in the middle again; at 160x50 each dot drawn as four
t = Terminal(['bash', SH, '-s', '7'], tag='co-big', env=ENV)
run(t, 1.0)
send(t, ' ', 0.5)
fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 50, 160, 0, 0))
t.screen.resize(50, 160)
run(t, 1.5)
lines = t.lines()
check('resized to 160x50: the field 160 x 46 characters, its rim two dots thick, the keys on the top line',
      lines[2][0] == '⣿' and lines[47][159] == '⣿' and lines[2][1] == '⠛' and
      lines[0].rstrip().endswith('P pause'), (lines[2][:2], lines[47][158:]))
fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 24, 80, 0, 0))
t.screen.resize(24, 80)
run(t, 1.0)
check('back to 80x24', t.lines()[1][0] == '⡏' and t.lines()[23][79] == '⣸' and 'LIVES 3' in t.lines()[0])
send(t, '\x1b', 0.1)
ok, same = ended(t)
check('Esc: the end, the terminal as it was', ok and same)
done(t)

# Ctrl-Z and fg, from a shell
t = Terminal(['bash', '--norc', '-i'], tag='co-shell', env=ENV)
run(t, 0.5)
t.send('bash %s\r' % SH)
run(t, 1.5)
send(t, ' ', 0.5)
mark = len(t.raw)
send(t, '\x1a', 0.6)
check('Ctrl-Z: the shell, its screen back, the cursor seen',
      not t.screen.cursor.hidden and b'\x1b[?1049l' in t.raw[mark:])
t.send('fg\r')
run(t, 1.0)
check('fg: the game drawn again, going on, the cursor hidden', t.lines()[1][0] == '⡏' and t.screen.cursor.hidden
      and 'LIVES 3' in t.lines()[0])
send(t, '\x1b', 0.5)
t.send('echo back$((20 + 22))\r')
run(t, 0.5)
check('Esc: back at the shell', 'back42' in screen(t))
done(t)
check('no shell errors in any of it', not errors, errors[:3])

# 8. the drawing, without a terminal's timing: the frames' cells and the screen
DRIVER = r'''
source <(head -n -1 "$1")
SIZE=$3; stty() { echo "$SIZE"; }
init_braille; init_field; layout; SEED=5; new_game; MSG='' MSGT=0; redraw
declare -i f=0 c v d
exec 5>"$2"
while read -r k; do
    KDIR=0 KDRAW=1
    [[ $k == *u* ]] && KDIR=1; [[ $k == *r* ]] && KDIR=2; [[ $k == *d* ]] && KDIR=3; [[ $k == *l* ]] && KDIR=4
    [[ $k == *S* ]] && KDRAW=2
    step; picture
    if ((f % 10 == 9)); then
        for ((c = 0; c < COLS * (ROWS - 1); c++)); do
            ((v = ${STATIC[c]:-0}, d = ${DYN[c]:-0}, d && (v = (v & ~0xfff) | d | DYNF[c] << 8 | (v & 0xff))))
            printf '%d ' $v >&5
        done
        echo >&5
        render; printf '\e]2;cp\a'
    else render; fi
    ((f++))
done
'''
FG = {0: 'default', 1: 'red', 2: 'cyan', 3: 'brightmagenta', 4: 'brightgreen', 5: 'brightcyan', 6: 'brightred',
      7: 'brightbrown', 8: 'brightwhite', 9: 'brightbrown'}     # (pyte's names: 93 is bright brown)
BG = {0: 'default', 1: 'blue', 2: 'red'}


def drawn(cols, rows, script):
    """the screen (as pyte has it) and the frames' cells, every tenth frame: (cells, attributes) pairs"""
    drv = os.path.join(HOME, 'drv.sh')
    exp = os.path.join(HOME, 'exp.txt')
    open(drv, 'w').write(DRIVER)
    r = subprocess.run(['bash', drv, SH, exp, '%d %d' % (rows, cols)], input=('\n'.join(script) + '\n').encode(),
                       capture_output=True, env=dict(os.environ, HOME=HOME))
    grids = [l for l in open(exp).read().split('\n') if l]
    scr, out = pyte.Screen(cols, rows), []
    stream = pyte.ByteStream(scr)
    for part, grid in zip(r.stdout.split(b'\x1b]2;cp\x07'), grids):
        stream.feed(part)
        cells = [scr.buffer[1 + c // cols][c % cols] for c in range(cols * (rows - 1))]
        cells = [(ch.data, ch.fg, ch.bg) for ch in cells]
        out.append((cells, [int(v) for v in grid.split()]))
    return out, r.stderr


def same(cell, v):
    data, fg, bg = cell
    want = chr(0x2800 + (v & 255)) if v & 255 else ' '
    return data == want and bg == BG[v >> 12 & 3] and (not v & 255 or fg == FG[v >> 8 & 15])


script = (['uF'] * 12 + ['lF'] * 80 + ['r'] * 30 + ['uS'] * 20 + ['rS'] * 40 + ['dS'] * 30 + [''] * 30 + ['F'] * 40 +
          ['l'] * 18)
for cols, rows in ((80, 24), (160, 50)):
    shots, err = drawn(cols, rows, script)
    bad = sum(1 for cells, attrs in shots for cell, v in zip(cells, attrs) if not same(cell, v))
    coloured = sum(1 for cells, attrs in shots for v in attrs if v >> 12)
    sc = 2 if cols >= 160 and rows >= 47 else 1
    fc, fr = 80 * sc, 23 * sc
    r0, c0 = (rows - 1 - fr) // 2, (cols - fc) // 2
    corners = [(r0 + r) * cols + c0 + c for r in (0, fr - 1) for c in (0, fc - 1)]
    check('%dx%d: the screen holds just the cells the frames made, colours too (30 times, 300 frames)' % (cols, rows),
          len(shots) == 30 and bad == 0 and coloured > 0 and not err, '%d frames, %d cells differ %s' %
          (len(shots), bad, err[:200]))
    check('... the field\'s rim all there, its four corners too', all(shots[-1][1][c] & 255 for c in corners) and
          all(shots[-1][1][(r0 + r) * cols + c0] & 255 and shots[-1][1][(r0 + r) * cols + c0 + fc - 1] & 255
              for r in range(fr)), [shots[-1][1][c] & 255 for c in corners])

print('playtest: %d of %d checks passed' % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
