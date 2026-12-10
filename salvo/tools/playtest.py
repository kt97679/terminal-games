#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - salvo.sh as players meet it, in a pseudo-terminal: -h and wrong options, no terminal, a terminal
too small, the title over the hills, Space to play; the keys (the barrel's tip going the arrow's way - up from the
left-hand gun with left, down with right; the charge up and down, PgUp and PgDn by ten), the turn shown lit, Space
firing: the shell's flight, the burst, the computer's turn (its barrel and charge moving as it aims, then its shot);
P to pause and go on; two players (-2: the right-hand gun's keys on its turn, its arrows the other way round); the
computer against itself (-0) to a round won; a resize; Ctrl-Z and fg in a shell; Esc, Ctrl-C; the terminal as it
was, no shell errors.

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

SH = os.path.abspath(os.environ.get('SALVO_SH', os.path.join(HERE, '..', 'salvo.sh')))
results = []
errors = []
TOP = re.compile(r'ANGLE +(\d+) +CHARGE +(\d+) +WIND (.+?) +(\d) : (\d) +ANGLE +(\d+) +CHARGE +(\d+)')


def run(t, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.02)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def top(t):
    m = TOP.search(t.lines()[0])
    if not m:
        return None
    g = m.groups()
    return dict(a0=int(g[0]), c0=int(g[1]), wind=g[2], w0=int(g[3]), w1=int(g[4]), a1=int(g[5]), c1=int(g[6]))


def lit(t):
    """which gun's numbers are shown in colour on the top line (its turn): 0, 1 or None"""
    row = t.screen.buffer[0]
    cols = [x for x in range(t.cols) if row[x].fg in ('brightcyan', 'cyan')]
    mag = [x for x in range(t.cols) if row[x].fg in ('brightmagenta', 'magenta')]
    return 0 if cols else (1 if mag else None)


def dots(t):
    return {(y, x) for y, ln in enumerate(t.lines()) if y for x, c in enumerate(ln) if 0x2801 <= ord(c) <= 0x28ff}


def screen(t):
    return '\n'.join(t.lines())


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


def start(args=(), cols=80, rows=24, tag='salvo'):
    return Terminal(['bash', SH] + list(args), cols=cols, rows=rows, tag=tag)


def keys(t, s, gap=0.06):
    for k in s:
        t.send({'L': '\x1b[D', 'R': '\x1b[C', 'U': '\x1b[A', 'D': '\x1b[B', 'P': '\x1b[5~', 'N': '\x1b[6~'}.get(k, k))
        run(t, gap)


def main():
    r = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
    check('-h: the usage', 'usage:' in r.stdout and '-l level' in r.stdout and '-2' in r.stdout)
    for bad in (['-l', '4'], ['-r', '0'], ['-s', 'x'], ['-q']):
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
    check('the title: S A L V O, the keys, the rounds, Space to play', 'S A L V O' in s and 'charge' in s and
          'first to win 3 rounds' in s and 'Space - play' in s)
    check('the hills drawn', len(dots(t)) > 500)
    t.send(' ')
    run(t, 0.8)
    a = top(t)
    check('Space: a match - 0 : 0, 45 degrees and 50 each, the left-hand gun lit', a and a['w0'] == a['w1'] == 0 and
          a['a0'] == 45 and a['c0'] == 50 and lit(t) == 0 and 'S A L V O' not in screen(t), str(a))
    keys(t, 'LLL')
    run(t, 0.3)
    check('left three times: the left-hand gun\'s barrel up to 48', top(t)['a0'] == 48)
    keys(t, 'RRRRR')
    run(t, 0.3)
    check('right five times: down to 43', top(t)['a0'] == 43)
    keys(t, 'UUP')
    run(t, 0.3)
    check('up twice and PgUp: the charge 62', top(t)['c0'] == 62)
    keys(t, 'NDD')
    run(t, 0.3)
    check('PgDn and down twice: 50', top(t)['c0'] == 50)
    keys(t, 'PP')                                   # (70: clear of its own gun, whatever the wind)
    before = dots(t)
    t.send(' ')
    run(t, 0.6)
    check('Space: fired - the shell flying, its trail', len(dots(t) - before) > 5)
    end = time.time() + 12
    while time.time() < end and lit(t) != 1:
        run(t, 0.1)
    check('the burst, then the computer\'s turn (its numbers lit)', lit(t) == 1)
    a1 = top(t)
    seen = set()
    end = time.time() + 6
    while time.time() < end and lit(t) == 1:
        run(t, 0.05)
        b = top(t)
        if b:
            seen.add((b['a1'], b['c1']))
    check('the computer aiming: its barrel and charge moving a step at a time, then its shot', len(seen) > 3)
    t.send('p')
    run(t, 0.5)
    s1 = screen(t)
    run(t, 1.0)
    check('P: paused, all still', 'paused' in screen(t) and screen(t) == s1)
    t.send('p')
    run(t, 0.5)
    check('P again: on', 'paused' not in screen(t))
    import fcntl
    import struct
    import termios
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 40, 120, 0, 0))
    t.screen.resize(40, 120)
    run(t, 1.0)
    check('resized to 120x40: the range drawn larger', max(y for y, x in dots(t)) > 30 and len(dots(t)) > 1000)
    t.send('\x1b')
    e, same = ended(t)
    check('Esc: the end, status 0, the terminal as it was', e and same)
    done(t)

    t = start(['-2', '-s', '6'], tag='two')
    run(t, 1)
    t.send(' ')
    run(t, 0.5)
    keys(t, 'UUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUU', 0.02)     # the charge to 100: off the side
    t.send(' ')
    end = time.time() + 10
    while time.time() < end and lit(t) != 1:
        run(t, 0.1)
    check('-2: after the left-hand gun\'s shot, the right-hand one lit, waiting for keys', lit(t) == 1)
    keys(t, 'LLRRRRR')
    run(t, 0.3)
    check('its arrows the other way round: left twice down, right five times up: 48', top(t)['a1'] == 48)
    keys(t, 'DD')
    run(t, 0.3)
    check('and its charge', top(t)['c1'] == 48)
    t.send('\x03')
    e, same = ended(t, status=False)
    check('Ctrl-C: the end, the terminal as it was', e and same)
    done(t)

    t = start(['-0', '-l', '3', '-s', '2'], tag='demo')
    run(t, 1)
    t.send(' ')
    end = time.time() + 60
    while time.time() < end and 'THE ROUND' not in screen(t) and 'BOTH GUNS' not in screen(t):
        run(t, 0.2)
    check('-0: the computer against itself, to a round won', 'THE COMPUTER (' in screen(t) and 'THE ROUND' in screen(t))
    t.send('\x1b')
    ended(t)
    done(t)

    t = Terminal(['bash', '--norc', '-i'], tag='sa-shell')               # Ctrl-Z and fg, from a shell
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
    check('fg: the game drawn again, the cursor hidden', t.screen.cursor.hidden and 'CHARGE' in t.lines()[0] and dots(t))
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
