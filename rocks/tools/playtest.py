#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - rocks.sh as players meet it, in a pseudo-terminal: -h and wrong options, a terminal too small, the
rocks drifting before a game with the keys over them, Space to start, the pace (30 frames a second), the keys as a
terminal sends them (each held a moment) and by the kitty keyboard protocol (held from press to release; the
protocol asked for, set and given back), the arrows both ways, the spin going on (and not with -m), fire and
hyperspace, P to stop and go on, a game's end (the score, the best kept in ~/.rocks, Space again), the terminal
resized, Esc, Ctrl-C, Ctrl-Z and fg, the terminal as it was; and, without a terminal's timing, the screen against
the dots of the frames.

usage: playtest.py      (needs pyte)

With ROCKS_STATS=1 the top line shows the frame, the turn and thrust taken (L R T), the ship's heading (in 1/256 of
a turn), the shots fired and the jumps.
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

SH = os.path.abspath(os.environ.get('ROCKS_SH', os.path.join(HERE, '..', 'rocks.sh')))
HOME = tempfile.mkdtemp(prefix='rocks-home-')
ENV = {'ROCKS_STATS': '1', 'HOME': HOME}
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
    print('%s %-66s %s' % ('ok  ' if ok else 'FAIL', name, info))


def stat(t):
    """the top line's numbers: score, ships, wave, best, frame, keys, fired, jumped"""
    m = re.search(r'SCORE (\d+) +SHIPS (\d+) +WAVE (\d+) +BEST (\d+)  F(\d+) (\S\S) a(\d+) fired (\d+) jumped (\d+)',
                  t.lines()[0])
    if not m:
        return None
    g = m.groups()
    return dict(score=int(g[0]), ships=int(g[1]), wave=int(g[2]), best=int(g[3]), frame=int(g[4]), keys=g[5],
                angle=int(g[6]), fired=int(g[7]), jumped=int(g[8]))


def keys(t):
    s = stat(t)
    return s and s['keys']


def dots(t, rows=None, cols=None):
    """the braille cells with dots: (row, col)"""
    out = set()
    for y, l in enumerate(t.lines()):
        for x, c in enumerate(l):
            if 0x2801 <= ord(c) <= 0x28ff and (rows is None or y in rows) and (cols is None or x in cols):
                out.add((y, x))
    return out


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


def kitty(t):
    """answer the probe as a terminal with the kitty keyboard protocol does"""
    end = time.time() + 3
    while time.time() < end and b'\x1b[?u' not in t.raw:
        t.pump(0.02)
    os.write(t.fd, b'\x1b[?0u\x1b[?62;22c')


def best_file(text=None):
    p = os.path.join(HOME, '.rocks')
    if text is None:
        return open(p).read().strip() if os.path.exists(p) else None
    open(p, 'w').write(text)


# 1. -h, wrong options, a small terminal
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h prints the options and the keys', p.returncode == 0 and '-s seed' in p.stdout and
      'no angular momentum' in p.stdout and 'Esc' in p.stdout)
for bad in (['-s', 'x'], ['-s', '1234567890'], ['-z'], ['-s']):
    p = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
    check('%s is refused' % ' '.join(bad), 'usage' in p.stdout)
for cols, rows in ((79, 24), (80, 23)):
    t = Terminal(['bash', SH], tag='rk-small', cols=cols, rows=rows, env=ENV)
    t.wait_exit(5)
    check('a %dx%d terminal is refused' % (cols, rows), 'at least 80x24' in screen(t))
    done(t)

# 2. before a game: the rocks drifting, the title and the keys over them; the best score from ~/.rocks
best_file('1234\n')
t = Terminal(['bash', SH, '-l'], tag='rk', env=ENV)
run(t, 1.0)
s = screen(t)
lines = t.lines()
hint = '←→ turn  ↑ thrust  Space fire  ↓ jump  P stop'
at = lines[11].find(hint)
check('the title, the keys, Space to play, centred', 'R O C K S' in s and 'Space - play   Esc - the end' in s and
      at > 0 and abs(at - (80 - at - len(hint))) <= 1, lines[11].rstrip())
st = stat(t)
check('the top line in reverse video: the score, the best one from ~/.rocks', st and st['best'] == 1234 and
      st['ships'] == 0 and all((0, x) in t.reverse() for x in range(10)), st)
d0 = dots(t)
run(t, 1.0)
check('the rocks drift', len(d0) > 20 and dots(t) != d0, '%d cells' % len(d0))
send(t, 'd', 0.3)
check('keys do nothing yet', stat(t)['keys'] == '--' and stat(t)['ships'] == 0)
n0 = stat(t)['frame']
run(t, 3.0)
fps = (stat(t)['frame'] - n0) / 3.0
check('the pace: 30 frames a second', 28 <= fps <= 31, '%.1f' % fps)

# 3. Space: a game, the ship in the middle; the keys as a terminal sends them, each held a moment
send(t, ' ', 0.5)
st = stat(t)
s = screen(t)
check('Space: a game - three ships, the first wave, the title gone', st['ships'] == 3 and st['wave'] == 1 and
      'R O C K S' not in s, st)
mid = dots(t, rows=range(9, 15), cols=range(36, 44))
check('the ship in the middle', len(mid) >= 2, mid)
send(t, 'd', 0.4)
a0 = stat(t)['angle']
run(t, 0.4)
a1 = stat(t)['angle']
send(t, 'a', 0.4)
a2 = stat(t)['angle']
run(t, 0.5)
check('a press of d: the ship spins on; one of a: it stops (each press 4 frames, the same push)',
      a1 != a0 and stat(t)['angle'] == a2 and a2 != 0, (a0, a1, a2, stat(t)['angle']))
send(t, 'd', 0.05)
a = keys(t)
run(t, 0.4)
check('d: a right turn for a moment, then not', a == 'R-' and keys(t) == '--', '%s then %s' % (a, keys(t)))
send(t, 'A', 0.05)
check('A (a capital): left', keys(t) == 'L-', keys(t))
run(t, 0.4)
send(t, 'a', 0.05)
send(t, 'd', 0.05)
check('a, then d at once: d (the last turn counts)', keys(t) == 'R-', keys(t))
run(t, 0.4)
for k, word, name in (('\x1b[D', 'L-', 'the left arrow: left'), ('\x1bOC', 'R-', 'the right arrow (application mode)'),
                      ('\x1b[A', '-T', 'the up arrow: thrust'), ('w', '-T', 'w: thrust')):
    send(t, k, 0.05)
    check(name, keys(t) == word, keys(t))
    run(t, 0.4)
send(t, 'd', 0.05)
send(t, 'w', 0.05)
check('d, then w: the turn and the thrust both', keys(t) == 'RT', keys(t))
run(t, 0.4)
f0 = stat(t)['fired']
send(t, ' ', 0.3)
check('Space: a shot', stat(t)['fired'] == f0 + 1, stat(t)['fired'] - f0)
send(t, 'f', 0.3)
check('f: another', stat(t)['fired'] == f0 + 2)
send(t, '   ', 0.3)
check('three presses at once: two shots (not two in a frame, nor in three)', stat(t)['fired'] in (f0 + 3, f0 + 4),
      stat(t)['fired'] - f0)
run(t, 1.0)
box = dots(t, rows=range(6, 18), cols=range(30, 50))
send(t, '\x1b[B', 0.3)
check('the down arrow: hyperspace', stat(t)['jumped'] == 1)
check('the ship gone', len(box - dots(t, rows=range(6, 18), cols=range(30, 50))) >= 1)
run(t, 1.0)
for k in range(4):                     # (the ship may have come back on a rock: then 2.5 s for a new one)
    send(t, 's', 0.3)
    if stat(t)['jumped'] == 2:
        break
    run(t, 1.0)
check('s: hyperspace again', stat(t)['jumped'] == 2)

# 4. P stops and goes on; Esc ends; the terminal as it was
send(t, 'p', 0.4)
s1 = screen(t)
run(t, 0.6)
check('P: stopped, the message, nothing moves', 'stopped - P goes on' in s1 and screen(t) == s1)
f1 = stat(t)['frame']
send(t, 'p', 0.6)
check('P again: on', 'stopped' not in screen(t) and stat(t)['frame'] > f1)
send(t, '\x1b', 0.1)
ok, same = ended(t)
check('Esc: the end, the terminal as it was', ok and same)
check('the best score not lower than it was: ~/.rocks as it was', best_file() == '1234', best_file())
done(t)

# 5. the kitty keyboard protocol: asked, set, held keys, given back
best_file('nonsense')
t = Terminal(['bash', SH], tag='rk-kitty', env=ENV)
kitty(t)
run(t, 1.0)
check('the protocol asked and set (report all keys, their release)', b'\x1b[>11u' in t.raw)
check('a ~/.rocks with no number in it: the best 0', stat(t)['best'] == 0, stat(t))
send(t, '\x1b[32u', 0.1)
send(t, '\x1b[32;1:3u', 0.5)
check('Space by the protocol: a game', stat(t)['ships'] == 3)
send(t, '\x1b[100u\x1b[100;1:3u', 0.4)
check('d pressed and let go within a frame: a frame\'s push, the ship spinning slowly', stat(t)['angle'] > 0,
      stat(t)['angle'])
send(t, '\x1b[97u\x1b[97;1:3u', 0.3)
a = stat(t)['angle']
run(t, 0.4)
check('... the same with a: stopped', stat(t)['angle'] == a, (a, stat(t)['angle']))
send(t, '\x1b[100u', 0.8)
a = keys(t)
send(t, '\x1b[100;1:2u', 0.3)
b = keys(t)
send(t, '\x1b[100;1:3u', 0.3)
check('d pressed: a right turn held, through its repeats, until released', a == 'R-' and b == 'R-' and
      keys(t) == '--', '%s %s %s' % (a, b, keys(t)))
a = stat(t)['angle']
run(t, 0.3)
check('d let go: the ship spins on (angular momentum)', stat(t)['angle'] != a, (a, stat(t)['angle']))
send(t, '\x1b[97u', 0.2)
send(t, '\x1b[100u', 0.3)
a = keys(t)
send(t, '\x1b[100;1:3u', 0.3)
b = keys(t)
send(t, '\x1b[97;1:3u', 0.2)
check('a held, d pressed: only d; d let go: neither (a is to be pressed again)', a == 'R-' and b == '--',
      '%s %s' % (a, b))
send(t, '\x1b[A', 0.5)
a = keys(t)
send(t, '\x1b[1;1:3A', 0.3)
check('the up arrow held, then let go', a == '-T' and keys(t) == '--', '%s %s' % (a, keys(t)))
f0 = stat(t)['fired']
send(t, '\x1b[32u', 0.3)
b = stat(t)['fired']
send(t, '\x1b[32;1:2u', 0.15)
send(t, '\x1b[32;1:2u', 0.15)
send(t, '\x1b[32;1:3u', 0.3)
check('Space: a shot when pressed, one each time it repeats', b == f0 + 1 and stat(t)['fired'] == f0 + 3,
      stat(t)['fired'] - f0)
send(t, '\x1b[115u', 0.1)
send(t, '\x1b[115;1:2u', 0.1)
send(t, '\x1b[115;1:3u', 0.3)
check('s: one jump, not one a repeat', stat(t)['jumped'] == 1, stat(t)['jumped'])
send(t, '\x1b[27u', 0.1)
ok, same = ended(t)
check('Esc by the protocol: the end, the protocol given back', ok and same and t.raw.rfind(b'\x1b[<u') >
      t.raw.rfind(b'\x1b[>11u'))
done(t)

# 6. a game's end (one ship, a small rock flying at it): the message, the score kept, Space again
os.unlink(os.path.join(HOME, '.rocks'))
LAST = os.path.join(HOME, 'last.sh')
open(LAST, 'w').write(r'''
source <(head -n -1 "$1")
eval "first_$(declare -f new_game)"
new_game() {
    first_new_game
    local -i i
    for ((i = 0; ${RS[i]:-0}; i++)); do :; done
    ((SHIPS = 1, RS[i] = 1, RK[i] = 0, RX[i] = SX + 80 * 256, RY[i] = SY, RVX[i] = -512, RVY[i] = 0, NROCKS++))
}
main
''')
t = Terminal(['bash', LAST, SH], tag='rk-over', env=ENV)
kitty(t)
run(t, 1.0)
send(t, '\x1b[32u\x1b[32;1:3u', 1.6)
s = screen(t)
st = stat(t)
check('the last ship lost: GAME OVER, the score (the crash counting)', 'G A M E   O V E R' in s and
      'score 100' in s and st['ships'] == 0 and st['best'] == 100, st)
check('the best score written to ~/.rocks at once', best_file() == '100', best_file())
check('Space not yet taken (a moment for the keys of the game to stop)', 'Space - again' not in s)
d0 = dots(t)
run(t, 1.5)
check('the rocks drift on; then Space for another game', dots(t) != d0 and 'Space - again   Esc - the end' in screen(t))
send(t, '\x1b[32u\x1b[32;1:3u', 0.5)
check('Space: another game', stat(t)['wave'] == 1 and 'G A M E' not in screen(t) and stat(t)['score'] == 0)
send(t, '\x1b[99;5u', 0.1)
ok, same = ended(t)
check('Ctrl-C (sent by the protocol as a key: the game takes it): the end, the protocol given back',
      ok and same and t.raw.rfind(b'\x1b[<u') > t.raw.rfind(b'\x1b[>11u'))
done(t)

# 7. -m; resized: the field the whole terminal again, places kept; a larger terminal: the keys on the top line
t = Terminal(['bash', SH, '-l', '-m', '-s', '7'], tag='rk-big', env=ENV)
run(t, 1.0)
send(t, ' ', 0.5)
send(t, 'd', 0.4)
a = stat(t)['angle']
run(t, 0.4)
check('-m: d turns the ship while it is held (4 frames, 24/256 of a turn), then it stops turning',
      a == 24 and stat(t)['angle'] == a, (a, stat(t)['angle']))
fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 50, 160, 0, 0))
t.screen.resize(50, 160)
run(t, 1.5)
d = dots(t)
check('resized to 160x50: the dots all over it, the keys at the right of the top line',
      max(p[0] for p in d) > 30 and max(p[1] for p in d) > 120 and t.lines()[0].rstrip().endswith('P stop'),
      (max(p[0] for p in d), max(p[1] for p in d), t.lines()[0].rstrip()[-20:]))
mid = dots(t, rows=range(22, 28), cols=range(76, 84))
check('the ship in the middle still', len(mid) >= 2, len(mid))
fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 24, 80, 0, 0))
t.screen.resize(24, 80)
run(t, 1.0)
check('back to 80x24', 'SHIPS 3' in t.lines()[0] and len(dots(t)) > 20 and not errors and not t.errors())
send(t, '\x03', 0.1)
ok, same = ended(t, status=False)
check('Ctrl-C: the end, the terminal as it was', ok and same)
done(t)

# Ctrl-Z and fg, from a shell
t = Terminal(['bash', '--norc', '-i'], tag='rk-shell', env=ENV)
run(t, 0.5)
t.send('bash %s -l\r' % SH)
run(t, 1.5)
send(t, ' ', 0.5)
mark = len(t.raw)
send(t, '\x1a', 0.6)
check('Ctrl-Z: the shell, its screen back, the cursor seen',
      not t.screen.cursor.hidden and b'\x1b[?1049l' in t.raw[mark:])
t.send('fg\r')
run(t, 1.0)
check('fg: the game drawn again, going on, the cursor hidden', len(dots(t)) > 10 and t.screen.cursor.hidden and
      'SHIPS 3' in t.lines()[0])
send(t, '\x1b', 0.5)
t.send('echo back$((20 + 22))\r')
run(t, 0.5)
check('Esc: back at the shell', 'back42' in screen(t))
done(t)
check('no shell errors in any of it', not errors, errors[:3])

# 8. the drawing, without a terminal's timing: the frames' dots and the screen
DRIVER = r'''
source <(head -n -1 "$1")
SIZE=$3; stty() { echo "$SIZE"; }
init_braille; layout; redraw; SEED=5; new_game
declare -i f=0 c
exec 5>"$2"
while read -r k; do
    ((KTURN = 0, KTHRUST = 0, KFIRE = 0, KHYPER = 0))
    [[ $k == *l* ]] && KTURN=-1; [[ $k == *r* ]] && KTURN=1; [[ $k == *t* ]] && KTHRUST=1; [[ $k == *f* ]] && KFIRE=1
    step; picture
    if ((f % 10 == 9)); then
        for ((c = 0; c < COLS * (ROWS - 1); c++)); do printf '%d ' ${CUR[c]:-0} >&5; done; echo >&5
        render; printf '\e]2;cp\a'
    else render; fi
    ((f++))
done
'''


def drawn(cols, rows, script):
    """the screen (as pyte has it) and the frames' dots, every tenth frame: (cells, dots) pairs"""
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
        cells = [scr.buffer[1 + c // cols][c % cols].data for c in range(cols * (rows - 1))]
        out.append((cells, [int(v) for v in grid.split()]))
    return out, r.stderr


script = (['rt'] * 20 + ['f', ''] * 30 + ['l'] * 15 + ['t'] * 30 + ['f', '', ''] * 20 + ['r', 'rf'] * 25 +
          [''] * 45 + ['tl'] * 20)
for cols, rows in ((80, 24), (160, 50)):
    shots, err = drawn(cols, rows, script)
    bad = sum(1 for cells, dots in shots for ch, v in zip(cells, dots) if ch != (chr(0x2800 + v) if v else ' '))
    check('%dx%d: the screen holds just the dots the frames drew (30 times, 300 frames)' % (cols, rows),
          len(shots) == 30 and bad == 0 and not err, '%d frames, %d cells differ %s' % (len(shots), bad, err[:200]))

print('playtest: %d of %d checks passed' % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
