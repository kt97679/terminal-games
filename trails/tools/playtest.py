#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - trails.sh as players meet it, in a pseudo-terminal: -h and wrong options, no terminal, a terminal
too small, the title over the arena, Space to play; the countdown, the cycles riding, the arrows and W A S D turning
yours, P to pause and go on, a crash into the wall and the round lost, the next round; two players (-2: W A S D the
cyan cycle, the arrows the amber one); the computer against itself (-0 -c 3) to a round won; a resize to 160x48 (the
squares doubled); Ctrl-Z and fg in a shell; Esc, Ctrl-C; the terminal as it was, no shell errors.

usage: playtest.py      (needs pyte)
"""
import os
import re
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal  # noqa: E402

SH = os.path.abspath(os.environ.get('TRAILS_SH', os.path.join(HERE, '..', 'trails.sh')))
results = []
errors = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.02)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def screen(t):
    return '\n'.join(t.lines())


def head(t, colour='cyan'):
    """the square of the cycle's head (its bright colour), in the arena's squares: (x, y), or None"""
    rows, cols = t.screen.lines, t.screen.columns
    big = cols >= 160 and rows >= 47
    orow = (rows - 1 - (46 if big else 23)) // 2
    ocol = (cols - (160 if big else 80)) // 2
    for r in range(1, rows):
        line = t.screen.buffer[r]
        for c in range(cols):
            ch = line[c]
            if big:
                if ch.fg == 'bright' + colour:
                    return ((c - ocol) // 2, r - 1 - orow)
            elif ch.fg == 'bright' + colour and ch.data in '▀█':
                return (c - ocol, 2 * (r - 1 - orow))
            elif (ch.fg == 'bright' + colour and ch.data == '▄') or ch.bg == 'bright' + colour:
                return (c - ocol, 2 * (r - 1 - orow) + 1)
    return None


def norm(f):
    return re.sub(r'rows \d+; columns \d+;', '', ' '.join(open(f).read().split()))


def ended(t, secs=4, status=True):
    end = time.time() + secs
    while time.time() < end and not os.path.exists(t.state_file + '.exit'):
        t.pump(0.05)
    run(t, 0.4)
    ok = os.path.exists(t.state_file + '.exit')
    same = ok and norm(t.state_file + '.before') == norm(t.state_file + '.after')
    return ok and (t.exit_code() == 0 or not status), same


def done(t):
    errors.extend(t.errors())
    t.cleanup()


def start(args=(), cols=80, rows=24, tag='trails'):
    return Terminal(['bash', SH] + list(args), cols=cols, rows=rows, tag=tag)


ARROWS = {'L': '\x1b[D', 'R': '\x1b[C', 'U': '\x1b[A', 'D': '\x1b[B'}


def until(t, cond, secs):
    end = time.time() + secs
    while time.time() < end and not cond():
        run(t, 0.03)
    return cond()


def main():
    r = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
    check('-h: the usage', 'usage:' in r.stdout and '-l level' in r.stdout and '-2' in r.stdout and '-c riders' in r.stdout)
    for bad in (['-l', '4'], ['-r', '0'], ['-c', '4'], ['-s', 'x'], ['-q']):
        r = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
        check('%s: the usage' % ' '.join(bad), 'usage:' in r.stdout)
    r = subprocess.run(['bash', SH], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    check('no terminal: says so', 'needs a terminal' in r.stdout and r.returncode == 1)
    t = start(cols=70, rows=20, tag='small')
    run(t, 1)
    check('70x20: too small, says so', 'at least 80x24' in screen(t))
    done(t)

    t = start(['-s', '4'])
    run(t, 1.5)
    s = screen(t)
    lines = t.lines()
    check('the title: T R A I L S, the keys, the rounds, Space to play', 'T R A I L S' in s and 'W A S D' in s and
          'first to win 3 rounds' in s and 'Space - play' in s)
    check('the arena: walls round the edge, under the top line', lines[1] == '█' + '▀' * 78 + '█' and
          lines[23] == '█' + '▄' * 78 + '█' and all(ln[0] == ln[79] == '█' for ln in lines[2:23]))
    check('the top line: CYAN 0 (YOU), AMBER 0, round 1', re.search(r'CYAN 0 \(YOU\) +AMBER 0 +ROUND 1', lines[0]),
          lines[0])
    t.send(' ')
    run(t, 0.4)
    check('Space: the countdown - ROUND 1, 3', 'ROUND 1' in screen(t) and ' 3 ' in screen(t) and
          'T R A I L S' not in screen(t))
    h0 = head(t)
    check('the cyan cycle at its place, left of the middle', h0 == (10, 23), str(h0))
    until(t, lambda: head(t) not in (h0, None), 4)
    run(t, 0.5)
    h1 = head(t)
    check('then riding: to the right, about 15 squares a second', h1 and h1[1] == 23 and h1[0] > 13, str(h1))
    t.send(ARROWS['U'])
    run(t, 0.5)
    h2 = head(t)
    check('up arrow: turned up', h2 and h2[1] < 21 and h2[0] <= h1[0] + 4, '%s -> %s' % (h1, h2))
    t.send('d')
    run(t, 0.4)
    h3 = head(t)
    check('D: turned right', h3 and h3[0] > h2[0] + 2 and h3[1] <= h2[1] - 1 + 3, '%s -> %s' % (h2, h3))
    t.send('p')
    run(t, 0.4)
    s1 = screen(t)
    run(t, 1.0)
    check('P: paused, all still', 'paused' in screen(t) and screen(t) == s1)
    t.send('p')
    run(t, 0.5)
    check('P again: on', 'paused' not in screen(t) and head(t) != h3)
    t.send('w')                                              # up, into the top wall
    ok = until(t, lambda: 'WINS ROUND 1' in screen(t), 6)
    check('W: up, into the wall - crashed, AMBER WINS ROUND 1', ok and 'AMBER WINS ROUND 1' in screen(t))
    ok = until(t, lambda: 'ROUND 2' in screen(t) and 'WINS' not in screen(t), 5)
    check('the next round: CYAN 0, AMBER 1, ROUND 2, the arena clear', ok and
          re.search(r'CYAN 0 \(YOU\) +AMBER 1 +ROUND 2', t.lines()[0]) and head(t) == (10, 23), t.lines()[0])
    import fcntl
    import struct
    import termios
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 48, 160, 0, 0))
    t.screen.resize(48, 160)
    run(t, 0.5)
    until(t, lambda: head(t) is not None, 2)
    ln = t.lines()
    check('resized to 160x48: the arena 160 wide, each square drawn twice as large',
          ln[1].strip() == '█' * 160 and head(t) is not None, str(head(t)))
    t.send('\x1b')
    e, same = ended(t)
    check('Esc: the end, status 0, the terminal as it was', e and same)
    done(t)

    t = start(['-2', '-s', '6'], tag='two')
    run(t, 1)
    check('-2: two players - W A S D the cyan, the arrows the amber', 'W A S D - CYAN' in screen(t) and
          re.search(r'CYAN 0 \(P1\) +AMBER 0 \(P2\)', t.lines()[0]), t.lines()[0])
    t.send(' ')
    until(t, lambda: head(t) not in ((10, 23), None), 5)
    run(t, 0.3)
    a0, b0 = head(t), head(t, 'brown')
    t.send('s')
    t.send(ARROWS['U'])
    run(t, 0.5)
    a1, b1 = head(t), head(t, 'brown')
    check('S: the cyan cycle down; up arrow: the amber one up', a1 and b1 and a1[1] > a0[1] + 2 and b1[1] < b0[1] - 2,
          '%s %s -> %s %s' % (a0, b0, a1, b1))
    t.send('\x03')
    e, same = ended(t, status=False)
    check('Ctrl-C: the end, the terminal as it was', e and same)
    done(t)

    t = start(['-0', '-c', '3', '-l', '3', '-s', '2'], tag='demo')
    run(t, 1)
    check('-0 -c 3: the computer\'s three riders, alone', re.search(r'CYAN 0 +AMBER 0 +VIOLET 0 +ROUND 1',
                                                                     t.lines()[0]) and 'YOU' not in t.lines()[0])
    t.send(' ')
    ok = until(t, lambda: 'WINS ROUND 1' in screen(t), 90)
    check('to a round won', ok, [ln for ln in t.lines() if 'WINS' in ln][:1])
    t.send('\x1b')
    ended(t)
    done(t)

    t = Terminal(['bash', '--norc', '-i'], tag='tr-shell')               # Ctrl-Z and fg, from a shell
    run(t, 0.5)
    t.send('bash %s\r' % SH)
    run(t, 1.5)
    t.send(' ')
    run(t, 0.5)
    mark = len(t.raw)
    t.send('\x1a')
    run(t, 0.6)
    check('Ctrl-Z: the shell, its screen back, the cursor seen', not t.screen.cursor.hidden and
          b'\x1b[?1049l' in t.raw[mark:])
    t.send('fg\r')
    run(t, 1.0)
    check('fg: the game drawn again, the cursor hidden', t.screen.cursor.hidden and 'ROUND' in t.lines()[0] and
          t.lines()[1].startswith('█▀'))
    t.send('\x1b')
    run(t, 0.5)
    t.send('exit\r')
    run(t, 0.5)
    done(t)
    print('%d checks, %d failed' % (len(results), results.count(False)))
    if errors:
        print('bash errors:', *errors, sep='\n  ')
    return 0 if all(results) and not errors else 1


if __name__ == '__main__':
    sys.exit(main())
