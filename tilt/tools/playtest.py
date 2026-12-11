#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - tilt.sh as players meet it, in a pseudo-terminal: -h and wrong options, no terminal, a terminal
too small; the title (A PINBALL TABLE) over the demo (the computer playing), the best score from ~/.tilt; Space: a game, the ball on
the plunger; the keys as a terminal sends them (-g: Space pulls the plunger and lets go when no more come, Z / and
the arrows lift the flippers for a while), N twice: DANGER; P to stop and go on; the kitty keyboard protocol (a
flipper up while its key is held, down as it is let go; the plunger let go as its key is); two players (-2); the
last ball drained: the game over, the best kept; a resize to 160x48 (each dot twice as large); Ctrl-Z and fg in a
shell; Esc, Ctrl-C; the terminal as it was, no shell errors.

usage: playtest.py      (needs pyte)
"""
import os
import re
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal  # noqa: E402

SH = os.path.abspath(os.environ.get('TILT_SH', os.path.join(HERE, '..', 'tilt.sh')))
HOME = tempfile.mkdtemp(prefix='tilt-home-')
ENV = {'HOME': HOME, 'TILT_STATS': '1'}
results = []
errors = []
TOP = re.compile(r'F(\d+) B(\d) X(-?\d+) Y(-?\d+) VX(-?\d+) VY(-?\d+) L(\d+) R(\d+) H(\d)(\d)(\d) P(\d+) D(\d+)')


def run(t, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.01)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def screen(t):
    return '\n'.join(t.lines())


def top(t):
    m = TOP.search(t.lines()[0])
    if not m:
        return None
    g = [int(v) for v in m.groups()]
    return dict(frame=g[0], bs=g[1], x=g[2], y=g[3], vx=g[4], vy=g[5], fl=g[6], fr=g[7], hl=g[8], hr=g[9], hp=g[10],
                pull=g[11], deep=g[12])


def dots(t):
    return {(y, x) for y, ln in enumerate(t.lines()) if y for x, c in enumerate(ln) if 0x2801 <= ord(c) <= 0x28ff}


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


def start(args=(), cols=80, rows=24, tag='tilt', sh=None):
    return Terminal(['bash'] + ([sh, SH] if sh else [SH]) + list(args), cols=cols, rows=rows, tag=tag, env=ENV)


def until(t, cond, secs):
    end = time.time() + secs
    while time.time() < end and not cond():
        run(t, 0.02)
    return cond()


def kitty(t):
    end = time.time() + 3
    while time.time() < end and b'\x1b[?u' not in t.raw:
        t.pump(0.02)
    os.write(t.fd, b'\x1b[?0u\x1b[?62;22c')


def main():
    r = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
    check('-h: the usage', 'usage:' in r.stdout and '-b balls' in r.stdout and '-2' in r.stdout and '-g' in r.stdout)
    for bad in (['-b', '4'], ['-s', 'x'], ['-q']):
        r = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
        check('%s: the usage' % ' '.join(bad), 'usage:' in r.stdout)
    r = subprocess.run(['bash', SH], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    check('no terminal: says so', 'needs a terminal' in r.stdout and r.returncode == 1)
    t = start(cols=70, rows=20, tag='small')
    run(t, 1)
    check('70x20: too small, says so', 'at least 80x24' in screen(t))
    done(t)

    open(os.path.join(HOME, '.tilt'), 'w').write('12345\n')
    t = start(['-g', '-s', '3'])
    run(t, 1.5)
    s = screen(t)
    check('the title: A PINBALL TABLE, Space - play, the keys; the best from ~/.tilt', 'A PINBALL TABLE' in s and
          'Space - play' in s and
          'left flipper' in s and 'BEST   12345' in s)
    d = dots(t)
    check('the table drawn: its walls, bumpers, flippers (36x23 characters)', len(d) > 200 and
          max(x for y, x in d) <= 36 and max(y for y, x in d) == 23, '%d cells' % len(d))
    a = top(t)
    ok = until(t, lambda: top(t) and top(t)['bs'] == 2, 4)
    run(t, 2)
    b = top(t)
    check('the demo: the computer launches the ball and plays', ok and b['frame'] > a['frame'] + 80 and b['deep'] == 0,
          '%s -> %s' % (a and a['frame'], b and b['frame']))
    sparks = ticker = False
    end = time.time() + 15
    while time.time() < end and not (sparks and ticker):
        t.pump(0.01)
        ticker = ticker or any('BUMPER' in ln or 'SLINGSHOT' in ln or 'TARGET' in ln for ln in t.lines()[12:15])
        sparks = sparks or any(t.screen.buffer[r][c].fg == 'brightbrown' and t.screen.buffer[r][c].bold and
                               0x2801 <= ord(t.screen.buffer[r][c].data or ' ') <= 0x28ff for r in range(1, 24) for c in range(37))
    check('its hits: sparks and lights in bright yellow in the table, the points in the panel\'s ticker', sparks and ticker)
    t.send(' ')
    run(t, 0.4)
    a = top(t)
    s = screen(t)
    check('Space: a game - score 0, ball 1 of 3, the ball on the plunger', 'SCORE  0' in s and 'BALL 1 OF 3' in s and
          a['bs'] == 1 and a['x'] == 66 and a['y'] == 86, str(a))
    t.send(' ')
    run(t, 0.3)
    p1 = top(t)['pull']
    ok = until(t, lambda: top(t)['bs'] == 2, 2)
    check('-g: Space - the plunger pulled while the key could be held (0.6 s), then let go: the ball up its lane',
          p1 > 5 and ok, 'pulled %d' % p1)
    t.send('z')
    run(t, 0.15)
    l1 = top(t)['fl']
    run(t, 0.9)
    l2 = top(t)['fl']
    check('Z: the left flipper up, down again 0.6 s later', l1 == 896 and l2 == 0, '%d %d' % (l1, l2))
    t.send('\x1b[C')
    run(t, 0.15)
    check('the right arrow: the right flipper', top(t)['fr'] == 896 and top(t)['fl'] == 0)
    t.send('\x1b[A')
    run(t, 0.15)
    check('the up arrow: both', top(t)['fr'] == 896 and top(t)['fl'] == 896)
    col0 = t.lines()[12].index('\u28b8')
    t.send('n')
    shifted, end = False, time.time() + 0.4
    while time.time() < end:
        t.pump(0.005)
        shifted = shifted or t.lines()[12].find('\u28b8') == col0 + 1
    check('N: the table shaken - drawn a column to the right for a moment, then back', shifted and
          t.lines()[12].index('\u28b8') == col0, str(col0))
    t.send('n')
    run(t, 0.2)
    check('N, N: the table nudged twice - DANGER', 'DANGER' in screen(t))
    t.send('p')
    run(t, 0.3)
    f1 = top(t)['frame']
    run(t, 0.8)
    check('P: stopped', 'stopped' in screen(t) and top(t)['frame'] == f1)
    t.send('p')
    run(t, 0.5)
    check('P again: on', 'stopped' not in screen(t) and top(t)['frame'] > f1 + 10)
    import fcntl
    import struct
    import termios
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 48, 160, 0, 0))
    t.screen.resize(48, 160)
    run(t, 1.0)
    d = dots(t)
    check('resized to 160x48: each dot drawn twice as large (72x46 characters)', d and max(y for y, x in d) > 40 and
          max(x for y, x in d) - min(x for y, x in d) > 65, '%d cells' % len(d))
    t.send('\x1b')
    e, same = ended(t)
    check('Esc: the end, status 0, the terminal as it was', e and same)
    done(t)

    t = start(['-s', '5'], tag='kitty')
    kitty(t)
    run(t, 1.0)
    check('the kitty keyboard protocol asked and set', b'\x1b[>11u' in t.raw)
    t.send('\x1b[32u\x1b[32;1:3u')                       # Space: a game
    run(t, 0.4)
    t.send('\x1b[32u')                                    # Space held for a second: the plunger's full pull
    run(t, 0.5)
    t.send('\x1b[32;1:2u')
    run(t, 0.6)
    p1 = top(t)['pull']
    t.send('\x1b[32;1:3u')
    run(t, 0.1)
    check('Space held: the plunger pulled all the way; let go: the ball launched', p1 == 50 and top(t)['bs'] == 2 and
          top(t)['vy'] < -500, '%d %d' % (p1, top(t)['vy']))
    t.send('\x1b[122u')                                   # Z held
    run(t, 1.0)
    l1 = top(t)['fl']
    t.send('\x1b[122;1:3u')
    run(t, 0.35)
    check('Z held a second: the flipper up all the while; let go: down', l1 == 896 and top(t)['fl'] == 0,
          '%d %d' % (l1, top(t)['fl']))
    t.send('\x1b[27u')
    e, same = ended(t)
    check('Esc by the protocol: the end, the protocol given back', e and same and t.raw.rfind(b'\x1b[<u') >
          t.raw.rfind(b'\x1b[>11u'))
    done(t)

    t = start(['-2', '-g', '-s', '6'], tag='two')
    run(t, 1.0)
    t.send(' ')
    run(t, 0.4)
    s = screen(t)
    check('-2: PLAYER 1 to play, PLAYER 2 beside', '> PLAYER 1' in s and '  PLAYER 2' in s)
    t.send('\x03')
    e, same = ended(t, status=False)
    check('Ctrl-C: the end, the terminal as it was', e and same)
    done(t)

    last = os.path.join(HOME, 'last.sh')                  # the last ball, straight into the drain
    open(last, 'w').write(r'''
f=$1
shift
source <(head -n -1 "$f")
eval "first_$(declare -f new_game)"
new_game() {
    first_new_game "$@"
    (($1 == 1)) && ((PBALL[0] = BALLS, BS = 2, BX = 32 * Q, BY = 80 * Q, VX = 0, VY = 300, PSC[0] = 500))
}
main "$@"
''')
    open(os.path.join(HOME, '.tilt'), 'w').write('10\n')
    t = start(['-g', '-s', '7'], tag='over', sh=last)
    run(t, 1.0)
    t.send(' ')
    ok = until(t, lambda: 'GAME OVER' in screen(t), 4)
    check('the last ball drained: GAME OVER, the score', ok and 'SCORE  500' in screen(t))
    ok = until(t, lambda: 'Space - again' in screen(t), 4)
    check('Space - again; the best (500) kept in ~/.tilt', ok and open(os.path.join(HOME, '.tilt')).read().strip() == '500')
    t.send('\x1b')
    ended(t)
    done(t)

    t = Terminal(['bash', '--norc', '-i'], tag='tl-shell', env=ENV)      # Ctrl-Z and fg, from a shell
    run(t, 0.5)
    t.send('bash %s -g\r' % SH)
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
    check('fg: the table drawn again, the cursor hidden', t.screen.cursor.hidden and len(dots(t)) > 200 and
          'BALL 1 OF 3' in screen(t))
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
