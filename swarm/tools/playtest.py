#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - swarm.sh as players meet it, in a pseudo-terminal: -h and wrong options, no terminal, a terminal
too small; the title over the swarm, the best score from ~/.swarm, Space to play, the wave's number; the keys as a
terminal sends them (-g: a press sets the ship gliding, the other way turns it, down stops it), Space firing, P to
pause and go on; the kitty keyboard protocol (asked; the ship moving while a key is held, stopping when it is let
go); two players (-2, at 120x30: thin lines either side of the field; A D W S and the arrows each moving and
firing their own ship); the last ship lost: the game over, the best score kept, Space again; a resize to 160x48
(each dot drawn twice as large); Ctrl-Z and fg in a shell; Esc, Ctrl-C; the terminal as it was, no shell errors.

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

SH = os.path.abspath(os.environ.get('SWARM_SH', os.path.join(HERE, '..', 'swarm.sh')))
HOME = tempfile.mkdtemp(prefix='swarm-home-')
ENV = {'HOME': HOME, 'SWARM_STATS': '1'}
results = []
errors = []
TOP = re.compile(r'(?:SCORE (\d+) +SHIPS (\d+)|1UP (\d+) +SHIPS (\d+) +2UP (\d+) +SHIPS (\d+)) +WAVE (\d+) +BEST (\d+)'
                 r'(?: +F(\d+) D(-?\d+) N(\d+) X(\d+),(\d+) M(-?\d+),(-?\d+))?')


def run(t, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.02)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def screen(t):
    return '\n'.join(t.lines())


def top(t):
    m = TOP.search(t.lines()[0])
    if not m:
        return None
    g = m.groups()
    n = lambda v: int(v) if v is not None else None   # noqa: E731
    if g[0] is not None:
        d = dict(score=[n(g[0])], ships=[n(g[1])])
    else:
        d = dict(score=[n(g[2]), n(g[4])], ships=[n(g[3]), n(g[5])])
    d.update(wave=n(g[6]), best=n(g[7]), frame=n(g[8]), nalive=n(g[10]), x=[n(g[11]), n(g[12])],
             shot=[n(g[13]), n(g[14])])
    return d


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


def start(args=(), cols=80, rows=24, tag='swarm', sh=None):
    return Terminal(['bash'] + ([sh, SH] if sh else [SH]) + list(args), cols=cols, rows=rows, tag=tag, env=ENV)


ARROWS = {'L': '\x1b[D', 'R': '\x1b[C', 'U': '\x1b[A', 'D': '\x1b[B'}


def until(t, cond, secs):
    end = time.time() + secs
    while time.time() < end and not cond():
        run(t, 0.03)
    return cond()


def kitty(t):
    """answer the probe as a terminal with the kitty keyboard protocol does"""
    end = time.time() + 3
    while time.time() < end and b'\x1b[?u' not in t.raw:
        t.pump(0.02)
    os.write(t.fd, b'\x1b[?0u\x1b[?62;22c')


def main():
    r = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
    check('-h: the usage', 'usage:' in r.stdout and '-l level' in r.stdout and '-2' in r.stdout and '-g' in r.stdout)
    for bad in (['-l', '4'], ['-s', 'x'], ['-q']):
        r = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
        check('%s: the usage' % ' '.join(bad), 'usage:' in r.stdout)
    r = subprocess.run(['bash', SH], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    check('no terminal: says so', 'needs a terminal' in r.stdout and r.returncode == 1)
    t = start(cols=70, rows=20, tag='small')
    run(t, 1)
    check('70x20: too small, says so', 'at least 80x24' in screen(t))
    done(t)

    open(os.path.join(HOME, '.swarm'), 'w').write('1234\n')
    t = start(['-g', '-s', '4'])
    run(t, 1.5)
    s = screen(t)
    a = top(t)
    check('the title: S W A R M, the keys (down to stop: -g), Space to play', 'S W A R M' in s and 'Space fire' in s and
          '↓ stop' in s and 'Space - play' in s)
    check('the swarm drawn, swaying; the best score from ~/.swarm', len(dots(t)) > 150 and a and a['best'] == 1234,
          str(a))
    t.send(' ')
    run(t, 0.5)
    a = top(t)
    check('Space: a game - score 0, 3 ships, WAVE 1 over the field', a and a['score'] == [0] and a['ships'] == [3] and
          a['wave'] == 1 and 'WAVE 1' in screen(t) and 'S W A R M' not in screen(t), str(a))
    t.send(ARROWS['L'])
    run(t, 0.3)
    x1 = top(t)['x'][0]
    run(t, 0.3)
    x2 = top(t)['x'][0]
    check('left, pressed once: the ship gliding left, on and on', x1 < 80 and x2 < x1 - 10, '%d %d' % (x1, x2))
    t.send(ARROWS['D'])
    run(t, 0.2)
    x1 = top(t)['x'][0]
    run(t, 0.4)
    check('down: stopped', top(t)['x'][0] == x1, '%d %d' % (x1, top(t)['x'][0]))
    t.send('d')
    run(t, 0.4)
    check('D: gliding right', top(t)['x'][0] > x1 + 10)
    t.send(' ')
    run(t, 0.15)
    sh = top(t)['shot'][0]
    check('Space: the shot up from the nose', 0 < sh < 80, str(sh))
    t.send('p')
    run(t, 0.4)
    s1 = screen(t)
    run(t, 1.0)
    check('P: stopped, all still', 'stopped' in screen(t) and screen(t) == s1)
    t.send('p')
    run(t, 0.5)
    check('P again: on', 'stopped' not in screen(t) and screen(t) != s1)
    import fcntl
    import struct
    import termios
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 48, 160, 0, 0))
    t.screen.resize(48, 160)
    run(t, 1.0)
    d = dots(t)
    check('resized to 160x48: each dot drawn twice as large, the field 46 rows high', d and max(y for y, x in d) > 30
          and max(x for y, x in d) > 100, '%d dots' % len(d))
    t.send('\x1b')
    e, same = ended(t)
    check('Esc: the end, status 0, the terminal as it was', e and same)
    done(t)

    t = start(['-s', '5'], tag='kitty')
    kitty(t)
    run(t, 1.0)
    check('the kitty keyboard protocol asked and set (all keys, their release); no stop key shown',
          b'\x1b[>11u' in t.raw and '↓ stop' not in screen(t))
    t.send('\x1b[32u\x1b[32;1:3u')
    run(t, 0.5)
    x0 = top(t)['x'][0]
    t.send('\x1b[100u')                                         # d held
    run(t, 0.4)
    x1 = top(t)['x'][0]
    t.send('\x1b[100;1:2u')
    run(t, 0.3)
    x2 = top(t)['x'][0]
    t.send('\x1b[100;1:3u')                                     # let go
    run(t, 0.2)
    x3 = top(t)['x'][0]
    run(t, 0.4)
    check('D held: the ship moving right, through the repeats; let go: stopped', x1 > x0 + 10 and x2 > x1 + 10 and
          top(t)['x'][0] == x3, '%d %d %d %d %d' % (x0, x1, x2, x3, top(t)['x'][0]))
    t.send('\x1b[1;1D')                                         # the left arrow held
    run(t, 0.4)
    x4 = top(t)['x'][0]
    t.send('\x1b[1;1:3D')
    run(t, 0.2)
    x5 = top(t)['x'][0]
    run(t, 0.3)
    check('the left arrow held: left; let go: stopped', x4 < x3 - 10 and top(t)['x'][0] == x5, '%d %d %d' % (x4, x5,
                                                                                                  top(t)['x'][0]))
    t.send('\x1b[27u')
    e, same = ended(t)
    check('Esc by the protocol: the end, the protocol given back', e and same and t.raw.rfind(b'\x1b[<u') >
          t.raw.rfind(b'\x1b[>11u'))
    done(t)

    t = start(['-2', '-g', '-s', '6'], cols=120, rows=30, tag='two')
    run(t, 1.2)
    check('-2 at 120x30: the title with both players\' keys, thin lines either side of the field',
          'A D move, W fire' in screen(t) and all(ln[19] == '│' and ln[100] == '│' for ln in t.lines()[5:20]),
          repr(t.lines()[6][17:22]))
    t.send(' ')
    run(t, 0.5)
    a = top(t)
    check('two ships: at a third and two thirds, 1UP and 2UP with 3 ships each', a and a['x'] == [53, 106] and
          a['ships'] == [3, 3], str(a))
    t.send('a')
    t.send(ARROWS['R'])
    run(t, 0.4)
    t.send('s')
    t.send(ARROWS['D'])
    run(t, 0.2)
    a = top(t)
    check('A and the right arrow: the first ship left, the second right; S and down: both stopped',
          a['x'][0] < 43 and a['x'][1] > 116, str(a['x']))
    t.send('w')
    run(t, 0.1)
    s1 = top(t)['shot']
    t.send(ARROWS['U'])
    run(t, 0.1)
    s2 = top(t)['shot']
    check('W: the first ship\'s shot; up: the second\'s', s1[0] > 0 and s1[1] == -1 and s2[1] > 0, '%s %s' % (s1, s2))
    t.send('\x03')
    e, same = ended(t, status=False)
    check('Ctrl-C: the end, the terminal as it was', e and same)
    done(t)

    last = os.path.join(HOME, 'last.sh')                        # one ship, a diver coming straight down on it
    open(last, 'w').write(r'''
f=$1
shift
source <(head -n -1 "$f")
eval "first_$(declare -f new_game)"
new_game() {
    first_new_game
    ((PL[0] = 1, AK[30] = 1, AM[30] = 2, AX[30] = (FW / 2 - 4) * Q, AY[30] = 60 * Q, AVX[30] = 0, AVY[30] = DV[LEVEL],
      AF[30] = 0, AT[30] = 0))
}
main "$@"
''')
    open(os.path.join(HOME, '.swarm'), 'w').write('10\n')
    t = start(['-g', '-s', '7'], tag='over', sh=last)
    run(t, 1.2)
    t.send(' ')
    ok = until(t, lambda: 'G A M E   O V E R' in screen(t), 5)
    check('the last ship lost: G A M E   O V E R, the score', ok and 'score 60' in screen(t), top(t))
    ok = until(t, lambda: 'Space - again' in screen(t), 5)
    check('... then Space - again; the best score (60) kept in ~/.swarm', ok and
          open(os.path.join(HOME, '.swarm')).read().strip() == '60')
    t.send(' ')
    run(t, 0.3)
    check('Space: a new game', top(t)['wave'] == 1 and 'WAVE 1' in screen(t) and 'G A M E' not in screen(t))
    t.send('\x1b')
    ended(t)
    done(t)

    t = Terminal(['bash', '--norc', '-i'], tag='sw-shell', env=ENV)      # Ctrl-Z and fg, from a shell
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
    check('fg: the game drawn again, the cursor hidden', t.screen.cursor.hidden and 'WAVE' in t.lines()[0] and
          len(dots(t)) > 100)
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
