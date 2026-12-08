#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - spacewar.sh as players meet it, in a pseudo-terminal: -h and wrong options, a terminal too small,
the scope and the console at 80x24 and at larger sizes (the panel beside the scope or a line under it), the ships
where the tape puts them, the pace (a frame as long as on the PDP-1), the keys as a terminal sends them (each held
a moment) and by the kitty keyboard protocol (held from press to release; the protocol asked for, set and given
back), hyperspace, the sense switches flipped, Space to stop and go on, a game's end with -c (the score, the halt,
Space), Esc, Ctrl-C, Ctrl-Z and fg, the terminal as it was.

usage: playtest.py      (needs pyte)
"""
import os
import re
import signal
import subprocess
import sys
import time

import pyte

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal  # noqa: E402

SH = os.environ.get('SPACEWAR_SH', os.path.join(HERE, '..', 'spacewar.sh'))
ENV = {'SPACEWAR_STATS': '1'}
results = []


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
    print('%s %-60s %s' % ('ok  ' if ok else 'FAIL', name, info))


def cw(t):
    m = re.search(r'cw (\d{6})', screen(t))
    return m.group(1) if m else None


def dots(t, rows=None, cols=None):
    """the braille cells with dots: (row, col)"""
    out = set()
    for y, l in enumerate(t.lines()):
        for x, c in enumerate(l):
            if 0x2801 <= ord(c) <= 0x28ff and (rows is None or y in rows) and (cols is None or x in cols):
                out.add((y, x))
    return out


def ended(t, secs=3):
    end = time.time() + secs
    while time.time() < end and not os.path.exists(t.state_file + '.exit'):
        t.pump(0.05)
    run(t, 0.4)
    ok = os.path.exists(t.state_file + '.exit')
    same = ok and open(t.state_file + '.before').read() == open(t.state_file + '.after').read()
    return ok, same


def kitty(t):
    """answer the probe as a terminal with the kitty keyboard protocol does"""
    end = time.time() + 3
    while time.time() < end and b'\x1b[?u' not in t.raw:
        t.pump(0.02)
    os.write(t.fd, b'\x1b[?0u\x1b[?62;22c')


# 1. -h, wrong options, a small terminal
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h prints the options and the keys', p.returncode == 0 and '-s switches' in p.stdout and 'Esc' in p.stdout)
for bad in (['-s', '7'], ['-g', '0'], ['-g', '32'], ['-m', '5'], ['-n', '6'], ['-w', 'x'], ['-z']):
    p = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
    check('%s is refused' % ' '.join(bad), 'usage' in p.stdout)
t = Terminal(['bash', SH], tag='sw-small', cols=79, rows=24, env=ENV)
t.wait_exit(5) if hasattr(t, 'wait_exit') else run(t, 2)
check('a 79x24 terminal is refused', 'at least 80x24' in screen(t))
t.cleanup()

# 2. the screen at 80x24: the console at the right, the ships where the tape starts them, the pace
t = Terminal(['bash', SH], tag='sw', env=ENV)
run(t, 1.5)
s = screen(t)
check('the console: the title, the scores, the switches, the keys, the arrows under the Wedge\'s',
      'SPACEWAR! 3.1' in s and re.search(r'Needle\s+0', s) and re.search(r'Wedge\s+0', s) and
      'switches . . . . . .' in s and 'A D  S  W  Q' in s and
      t.lines()[10][54:].startswith('or      \u2190 \u2192  \u2191 Spc \u2193'), t.lines()[10][52:])
d = dots(t)
needle = [p for p in d if p[0] <= 7 and 30 <= p[1] <= 52]
wedge = [p for p in d if p[0] >= 15 and 5 <= p[1] <= 26]
check('the Needle at the upper right, the Wedge at the lower left', len(needle) >= 3 and len(wedge) >= 3,
      '%d, %d cells' % (len(needle), len(wedge)))
check('the sun at the centre', len([p for p in d if 9 <= p[0] <= 14 and 25 <= p[1] <= 32]) >= 1)
check('no keys, no buttons', cw(t) == '000000', cw(t))
n0 = t.raw.count(b'cw ')
run(t, 4.0)
fps = (t.raw.count(b'cw ') - n0) / 4.0
check('the pace: about 21 frames a second, as the PDP-1 drew them', 17 <= fps <= 24, '%.1f' % fps)

# 3. the keys as a terminal sends them: each held a moment
send(t, 's', 0.1)
a = cw(t)
run(t, 0.4)
check('s: the Needle\'s thrust for a moment, then off', a == '100000' and cw(t) == '000000', '%s then %s' % (a, cw(t)))
send(t, 'K', 0.1)
check('K (a capital): the Wedge\'s thrust', cw(t) == '000002', cw(t))
run(t, 0.4)
send(t, 'w', 0.1)
check('w: the Needle fires', cw(t) == '040000', cw(t))
run(t, 0.4)
box = dots(t, rows=range(0, 12), cols=range(33, 53))     # the Needle (it has fallen a little) and some stars
send(t, 'q', 0.1)
check('q: both of the Needle\'s turn buttons, hyperspace', cw(t) == '600000', cw(t))
run(t, 0.5)
gone = box - dots(t, rows=range(0, 12), cols=range(33, 53))
check('the Needle gone into hyperspace', len(gone) >= 3, '%d of %d cells there gone' % (len(gone), len(box)))
send(t, 'adjl', 0.1)
check('a d j l together: each turn lets go of the other, the last ones count', cw(t) == '200004', cw(t))
run(t, 0.4)
for a, b, word, name in (('a', 'd', '200000', 'A, then D at once: only D (not hyperspace)'),
                         ('\x1b[D', '\x1b[C', '000004', 'left, then right at once: only right'),
                         ('j', '\x1b[C', '000004', 'J, then the right arrow: only the arrow'),
                         ('d', 's', '300000', 'D, then S: the turn and the thrust both')):
    send(t, a, 0.05)
    send(t, b, 0.07)
    check(name, cw(t) == word, cw(t))
    run(t, 0.4)
for keys, word, name in (('\x1b[D', '000010', 'the left arrow: the Wedge turns left'),
                         ('\x1bOC', '000004', 'the right arrow (in the application mode): right'),
                         ('\x1b[A', '000002', 'the up arrow: thrust'), (' ', '000001', 'Space: fire'),
                         ('\x1b[B', '000014', 'the down arrow: hyperspace')):
    send(t, keys, 0.1)
    check(name, cw(t) == word, cw(t))
    run(t, 0.4)
send(t, '1', 0.3)
send(t, '5', 0.3)
check('1 and 5 flip sense switches 1 and 5', 'switches 1 . . . 5 .' in screen(t))
send(t, '1', 0.1)
send(t, '5', 0.3)
check('and back', 'switches . . . . . .' in screen(t))

# 4. P stops and goes on; Esc ends; the terminal as it was
send(t, 'p', 0.4)
s1 = screen(t)
run(t, 0.6)
check('P: stopped, the message, nothing moves', 'stopped - P goes on' in s1 and screen(t) == s1)
send(t, 'p', 0.6)
check('P again: on', 'stopped' not in screen(t) and screen(t) != s1)
send(t, '\x1b', 0.1)
ok, same = ended(t)
check('Esc: the end, the terminal as it was', ok and same)
t.cleanup()

# 5. the kitty keyboard protocol: asked, set, held keys, given back
t = Terminal(['bash', SH], tag='sw-kitty', env=ENV)
kitty(t)
run(t, 1.0)
check('the protocol asked and set (report all keys, their release)', b'\x1b[>11u' in t.raw)
send(t, '\x1b[115u', 0.8)
a = cw(t)
send(t, '\x1b[115;1:2u', 0.3)
b = cw(t)
send(t, '\x1b[115;1:3u', 0.3)
check('s pressed: thrust held, through its repeats, until released',
      a == '100000' and b == '100000' and cw(t) == '000000', '%s %s %s' % (a, b, cw(t)))
send(t, '\x1b[106u', 0.1)
send(t, '\x1b[105u', 0.5)
a = cw(t)
send(t, '\x1b[106;1:3u', 0.3)
check('j and i held together, then j let go', a == '000011' and cw(t) == '000001', '%s %s' % (a, cw(t)))
send(t, '\x1b[97u', 0.2)
send(t, '\x1b[100u', 0.3)
a = cw(t)
send(t, '\x1b[100;1:3u\x1b[97;1:3u', 0.3)
check('a held, d pressed: a let go, only d (both turns would be hyperspace)', a == '200001' and cw(t) == '000001',
      '%s %s' % (a, cw(t)))
send(t, '\x1b[105;1:3u', 0.2)
send(t, '\x1b[50u\x1b[50;1:3u', 0.4)
check('2 by the protocol flips switch 2', 'switches . 2 . . . .' in screen(t))
send(t, '\x1b[A', 0.3)
send(t, '\x1b[32u', 0.4)
a = cw(t)
send(t, '\x1b[1;1:3A', 0.3)
b = cw(t)
send(t, '\x1b[32;1:3u', 0.3)
check('the up arrow and Space held by the protocol, then let go one by one',
      a == '000003' and b == '000001' and cw(t) == '000000', '%s %s %s' % (a, b, cw(t)))
send(t, '\x1b[27u', 0.1)
ok, same = ended(t)
check('Esc by the protocol: the end, the protocol given back', ok and same and t.raw.rfind(b'\x1b[<u') >
      t.raw.rfind(b'\x1b[>11u'))
t.cleanup()

# 6. a larger terminal: the scope larger; a wide and low one: the line under it
t = Terminal(['bash', SH], tag='sw-big', cols=160, rows=50, env=ENV)
run(t, 1.5)
d = dots(t)
check('160x50: the scope 100x50 cells, the console at its right', max(p[1] for p in d) - min(p[1] for p in d) > 80 and
      'SPACEWAR! 3.1' in screen(t) and t.lines()[1].find('SPACEWAR') > 100)
send(t, '\x03', 0.1)
ok, same = ended(t)
check('Ctrl-C: the end, the terminal as it was', ok and same)
t.cleanup()
t = Terminal(['bash', SH], tag='sw-low', cols=100, rows=40, env=ENV)
run(t, 1.5)
w = max(p[1] for p in dots(t)) - min(p[1] for p in dots(t)) + 1
check('100x40: the scope 78 cells wide, the console a line under it',
      re.search(r'Needle 0  Wedge 0  switches', t.lines()[39]) and 'SPACEWAR! 3.1' not in screen(t) and
      60 <= w <= 78, 'the dots %d wide' % w)
send(t, '\x1b', 0.1)
ok, same = ended(t)
check('Esc, the terminal as it was', ok and same)
t.cleanup()

# Ctrl-Z and fg, from a shell
t = Terminal(['bash', '--norc', '-i'], tag='sw-shell', env=ENV)
run(t, 0.5)
t.send('bash %s\r' % SH)
run(t, 2.0)
mark = len(t.raw)
send(t, '\x1a', 0.6)
check('Ctrl-Z: the shell, its screen back, the cursor seen',
      not t.screen.cursor.hidden and b'\x1b[?1049l' in t.raw[mark:])
t.send('fg\r')
run(t, 1.0)
check('fg: the game drawn again, the cursor hidden', len(dots(t)) > 10 and t.screen.cursor.hidden)
send(t, '\x1b', 0.5)
t.send('echo back$((20 + 22))\r')
run(t, 0.5)
check('Esc: back at the shell', 'back42' in screen(t))
t.cleanup()

# 7. the computer: -n 3 flies the Needle, the arrows the Wedge; -w 2 the Wedge, the arrows the Needle; both
t = Terminal(['bash', SH, '-n', '3'], tag='sw-n', env=ENV)
run(t, 1.0)
check('-n 3: the console says so, the arrows under the Wedge', 'Needle  computer, 3' in screen(t) and
      t.lines()[10][54:].startswith('or      \u2190'), t.lines()[10][52:])
words = set()
for _ in range(40):
    run(t, 0.1)
    words.add(cw(t))
check('the computer presses the Needle\'s buttons', any(w and w[:2] != '00' for w in words), ' '.join(sorted(words)))
send(t, '\x1b[D', 0.1)
check('the left arrow turns the Wedge', cw(t)[-2:] == '10', cw(t))
send(t, '\x1b', 0.1)
ok, same = ended(t)
check('Esc', ok and same)
t.cleanup()
t = Terminal(['bash', SH, '-w', '2'], tag='sw-w', env=ENV)
run(t, 1.0)
check('-w 2: the console says so, the arrows under the Needle', 'Wedge   computer, 2' in screen(t) and
      t.lines()[9][54:].startswith('or      \u2190') and 'Wedge   computer' in t.lines()[10], t.lines()[10][52:])
send(t, '\x1b[A', 0.1)
check('the up arrow: the Needle\'s thrust', int(cw(t), 8) & 0o100000, cw(t))
send(t, '\x1b', 0.1)
ok, same = ended(t)
check('Esc', ok and same)
t.cleanup()
t = Terminal(['bash', SH, '-n', '1', '-w', '5'], tag='sw-nw', env=ENV)
run(t, 3.0)
check('-n 1 -w 5: two computers, no keys on the console',
      'Needle  computer, 1' in screen(t) and 'Wedge   computer, 5' in screen(t) and 'turn' not in screen(t))
send(t, '\x1b', 0.1)
ok, same = ended(t)
check('Esc', ok and same)
t.cleanup()

# 8. -c: the game's end, the score in the console's lights, the halt, Space (no buttons: the ships fall together)
t = Terminal(['bash', SH, '-c'], tag='sw-c', env=ENV)
end = time.time() + 45
while time.time() < end and 'goes on' not in screen(t):
    t.pump(0.1)
s = screen(t)
check('-c: after a game the score, the machine halted', 'Needle 0  Wedge 0 - Space goes on' in s, '')
run(t, 0.5)
check('halted: nothing moves', screen(t) == s)
send(t, ' ', 1.0)
check('Space: the next game', 'goes on' not in screen(t) and len(dots(t)) > 10)
send(t, '\x1b', 0.1)
ok, same = ended(t)
check('Esc', ok and same)
t.cleanup()

# 9. the drawing, without a terminal's timing: the frames' dots and the screen; an explosion's sparks
DRIVER = r'''
source <(head -n -1 "$1")
stty() { echo "$3"; }
init_braille; init_stars; layout; redraw; SS=8#$4; a6
declare -i f=0 c
exec 5>"$2"
while read -r w; do
    CW=8#$w; ml0
    if ((f % 10 == 9)); then
        for ((c = 0; c < W * N / 4; c++)); do printf '%d ' $(( ${CUR[c]:-0} | ${PREV[c]:-0} )) >&5; done; echo >&5
        render; printf '\e]2;cp\a'
    else render; fi
    ((f++))
done
echo "$R0 $C0 $W $N" >&5
'''


def drawn(cols, rows, words, switches=0):
    """the screen (as pyte has it) and what the frames drew, every tenth frame: a list of (screen cells, dots)"""
    open('/tmp/spacewar-drv.sh', 'w').write(DRIVER)
    r = subprocess.run(['bash', '/tmp/spacewar-drv.sh', SH, '/tmp/spacewar-exp.txt', '%d %d' % (rows, cols),
                        '%o' % switches], input=('\n'.join(words) + '\n').encode(), capture_output=True)
    lines = open('/tmp/spacewar-exp.txt').read().split('\n')
    r0, c0, w, n = (int(x) for x in [l for l in lines if l.count(' ') == 3][-1].split())
    scr, out = pyte.Screen(cols, rows), []
    stream = pyte.ByteStream(scr)
    for part, grid in zip(r.stdout.split(b'\x1b]2;cp\x07'), [l for l in lines if l.count(' ') > 10]):
        stream.feed(part)
        cells = [scr.buffer[r0 - 1 + c // w][c0 - 1 + c % w].data for c in range(w * n // 4)]
        out.append((cells, [int(v) for v in grid.split()], w))
    return out


sys.path.insert(0, HERE)
import compare  # noqa: E402
words = []
for line in compare.made_up(5, 300, 0, 0):
    p = line.split()
    if p[0] == 'f':
        words += [p[2]] * int(p[1])
for cols, rows in ((80, 24), (160, 50)):
    shots = drawn(cols, rows, words)
    bad = sum(1 for cells, dots, w in shots for ch, v in zip(cells, dots) if ch != (chr(0x2800 + v) if v else ' '))
    check('%dx%d: the screen holds just the dots the frames drew (30 times, 300 frames)' % (cols, rows),
          len(shots) == 30 and bad == 0, '%d cells differ' % bad)
shots = drawn(80, 24, ['0'] * 340, 0o06)              # no stars, the star kills: both ships fall in and explode
cells, dots, w = shots[-1]
far = [c for c, v in enumerate(dots) if v and (abs(c // w - 11.5) > 7 or abs(c % w - 23.5) > 15)]
check('a magnified explosion\'s far sparks stay near it (not round the scope\'s corners)',
      sum(1 for v in dots if v) > 20 and not far, '%d dots, %d far out' % (sum(1 for v in dots if v), len(far)))

print('playtest: %d of %d checks passed' % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
