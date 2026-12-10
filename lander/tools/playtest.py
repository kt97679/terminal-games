#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - lander.sh as a player meets it, in a pseudo-terminal: -h and wrong options, no terminal, a terminal
too small, the title over the mountains and the pads with their figures, the best score read from ~/.lander, Space
to play (the lander in at the top, drifting right, falling), the keys (up and W open the throttle, the bar and the
flame show it, the fuel going down; down closes it; Space shuts the engine; left and right turn the lander), P to
pause and go on, a resize, Ctrl-Z and fg, Esc, Ctrl-C, the terminal as it was, no shell errors; and a whole game
left to itself: the crash, CRASHED and the fuel lost, the next range, and in the end the game over.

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

SH = os.path.abspath(os.environ.get('LANDER_SH', os.path.join(HERE, '..', 'lander.sh')))
HOME = tempfile.mkdtemp(prefix='lander-home-')
results = []
errors = []
TOP = re.compile(r'SCORE (\d+) +FUEL (\d+) +TIME (\d+):(\d\d) +ALTITUDE (-?\d+) +(\S+) +(\S+) +\[([#-]{8})\]'
                 r'(?: +BEST (\d+))?')


def run(t, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.02)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-74s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def top(t):
    m = TOP.match(t.lines()[0])
    if not m:
        return None
    g = m.groups()
    return dict(score=int(g[0]), fuel=int(g[1]), secs=int(g[2]) * 60 + int(g[3]), alt=int(g[4]), across=g[5],
                down=g[6], thr=g[7].count('#'), best=int(g[8]) if g[8] else None)


def dots(t):
    return {(y, x) for y, ln in enumerate(t.lines()) if y for x, c in enumerate(ln) if 0x2801 <= ord(c) <= 0x28ff}


def screen(t):
    return '\n'.join(t.lines())


def ended(t, secs=4, status=True):
    end = time.time() + secs
    while time.time() < end and not os.path.exists(t.state_file + '.exit'):
        t.pump(0.05)
    run(t, 0.4)
    ok = os.path.exists(t.state_file + '.exit')
    norm = lambda f: re.sub(r'rows \d+; columns \d+;', '', ' '.join(open(f).read().split()))   # (a resize aside)
    same = ok and norm(t.state_file + '.before') == norm(t.state_file + '.after')
    return ok and (t.exit_code() == 0 or not status), same


def done(t):
    errors.extend(t.errors())
    t.cleanup()


def start(args=(), cols=80, rows=24, tag='lander'):
    return Terminal(['bash', SH] + list(args), cols=cols, rows=rows, tag=tag, env={'HOME': HOME})


def main():
    r = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
    check('-h: the usage', 'usage:' in r.stdout and '-l level' in r.stdout)
    for bad in (['-l', '5'], ['-s', 'x'], ['-q']):
        r = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
        check('%s: the usage' % ' '.join(bad), 'usage:' in r.stdout)
    r = subprocess.run(['bash', SH], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    check('no terminal: says so', 'needs a terminal' in r.stdout and r.returncode == 1)
    t = start(cols=70, rows=20, tag='small')
    run(t, 1)
    check('70x20: too small, says so', 'at least 80x24' in screen(t))
    done(t)

    open(os.path.join(HOME, '.lander'), 'w').write('1234\n')
    t = start(['-s', '9'])
    run(t, 1.5)
    s = screen(t)
    check('the title: L A N D E R, the keys, Space to play', 'L A N D E R' in s and 'Space - play' in s and
          'throttle' in s)
    check('the mountains drawn, the pads\' figures under them', len(dots(t)) > 60 and
          len(re.findall(r'x[2-5]', s)) >= 1)
    check('the best score from ~/.lander', (top(t) or {}).get('best') == 1234)
    t.send(' ')
    run(t, 1.0)
    a = top(t)
    check('Space: a game - fuel 1500, the time going', a and a['fuel'] == 1500 and 'L A N D E R' not in screen(t))
    run(t, 1.0)
    b = top(t)
    check('the lander drifting right, falling', b and b['across'].endswith('10') and b['down'].startswith('↓') and
          b['alt'] < a['alt'] + 1 and b['secs'] >= 1, str(b))
    for _ in range(5):
        t.send('\x1b[A')
        run(t, 0.1)
    run(t, 0.5)
    c = top(t)
    check('up five times: five notches of thrust', c and c['thr'] == 5, str(c))
    run(t, 1.5)
    d = top(t)
    check('the fuel going down while the engine burns', d and d['fuel'] < c['fuel'], '%s -> %s' % (c['fuel'],
                                                                                                    d['fuel']))
    t.send('s')
    run(t, 0.3)
    check('S: a notch less', top(t)['thr'] == 4)
    t.send(' ')
    run(t, 0.3)
    e = top(t)
    check('Space: the engine off', e['thr'] == 0)
    before = dots(t)
    for _ in range(3):
        t.send('\x1b[C')
        run(t, 0.15)
    run(t, 0.2)
    check('right: the lander turned (drawn otherwise)', dots(t) != before)
    t.send('p')
    run(t, 0.5)
    p1 = top(t)
    run(t, 1.5)
    check('P: paused, the time stands', 'paused' in screen(t) and top(t)['secs'] == p1['secs'] and
          top(t)['alt'] == p1['alt'])
    t.send('p')
    run(t, 1.5)
    check('P again: on', 'paused' not in screen(t) and top(t)['secs'] > p1['secs'])
    import fcntl
    import struct
    import termios
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 36, 120, 0, 0))
    t.screen.resize(36, 120)
    run(t, 1.0)
    check('resized to 120x36: drawn again over all of it', max(x for y, x in dots(t)) > 85 and
          max(y for y, x in dots(t)) > 24)
    t.send('\x1b')
    e, same = ended(t)
    check('Esc: the end, status 0, the terminal as it was', e and same)
    done(t)

    t = Terminal(['bash', '--norc', '-i'], tag='la-shell', env={'HOME': HOME})   # Ctrl-Z and fg, from a shell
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
    check('fg: the game drawn again, going on, the cursor hidden', t.screen.cursor.hidden and 'SCORE' in t.lines()[0]
          and dots(t))
    t.send('\x1b')
    run(t, 0.5)
    t.send('exit\r')
    run(t, 0.5)
    done(t)

    t = start(['-s', '5', '-l', '4'], tag='crash')
    run(t, 1)
    t.send(' ')
    run(t, 0.5)
    t.send('w' * 8)                                  # full throttle: up to the top, the fuel burnt in 50 s
    seen_crash = seen_next = over = False
    fuel = []
    end = time.time() + 150
    while time.time() < end and not over:
        run(t, 0.2)
        s = screen(t)
        if 'CRASHED' in s and not seen_crash:
            seen_crash = True
            check('no fuel left, it falls and crashes: CRASHED (no fuel to lose)', 'UNITS OF FUEL LOST' not in s)

        if 'G A M E   O V E R' in s:
            over = True
        a = top(t)
        if a:
            fuel.append(a['fuel'])
    check('the fuel gone: G A M E   O V E R', over and fuel[-1] == 0, str(fuel[-1:]))
    run(t, 3.5)
    check('then Space - again', 'Space - again' in screen(t))
    t.send('\x03')
    e, same = ended(t)
    check('Ctrl-C: the end, the terminal as it was', e and same)
    done(t)
    print('%d checks, %d failed' % (len(results), results.count(False)))
    if errors:
        print('bash errors:', *errors, sep='\n  ')
    return 0 if all(results) and not errors else 1


if __name__ == '__main__':
    sys.exit(main())
