#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - vault.sh as players meet it, in a pseudo-terminal: -h and wrong options, no terminal, a terminal too
small; the title with its runner, who goes all the way round; Space to play; the keys as a terminal sends them (-g:
a press sets you running, on and on, down stops, up jumps or climbs) and by the kitty keyboard protocol (a key acts
while it is held); a strike; the map, P; a resize to 160x48 (the figure twice as large); 256 colours (-8); the end of
a game and the best score kept; the game and the test mode playing the same keys to the same end (VAULT_KEYS); Ctrl-Z
and fg in a shell; Esc, Ctrl-C; the terminal as it was, no shell errors.

usage: playtest.py      (needs pyte)
"""
import fcntl
import os
import re
import signal
import struct
import subprocess
import sys
import tempfile
import termios
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal  # noqa: E402

SH = os.path.abspath(os.environ.get('VAULT_SH', os.path.join(HERE, '..', 'vault.sh')))
HOME = tempfile.mkdtemp(prefix='vault-home-')
BEST = os.path.join(HOME, '.vault')
ENV = {'HOME': HOME, 'VAULT_STATS': '1', 'COLORTERM': 'truecolor'}
results, errors = [], []
TOP = re.compile(r'F(\d+) S(\d) X(-?\d+) Y(-?\d+) D(-?\d) H(\d) A(\d+) W(\d) R(-?\d+) P(\w*) L(\d+)')
ARROWS = {'L': '\x1b[D', 'R': '\x1b[C', 'U': '\x1b[A', 'D': '\x1b[B'}


def run(t, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.01)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-88s %s' % ('ok  ' if ok else 'FAIL', name, '' if ok else info), flush=True)


def screen(t):
    return '\n'.join(t.lines())


def top(t):
    m = TOP.search(t.lines()[0])
    return dict(zip('f s x y d h a w r p l'.split(), [int(v) if v.lstrip('-').isdigit() else v for v in m.groups()])) if m else {}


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
    return ok and (t.exit_code() == 0 or not status) and same


def done(t):
    errors.extend(e[-300:] for e in t.errors())
    t.cleanup()


def start(args=(), cols=150, rows=24, tag='vault', sh=None, env=None):
    return Terminal(['bash'] + ([sh, SH] if sh else [SH]) + list(args), cols=cols, rows=rows, tag=tag, env=dict(ENV, **(env or {})))


def until(t, cond, secs):
    end = time.time() + secs
    while time.time() < end and not cond():
        run(t, 0.02)
    return cond()


def kitty(t):
    """answer the probe as a terminal with the kitty keyboard protocol does"""
    end = time.time() + 3
    while time.time() < end and b'\x1b[?u' not in t.raw:
        t.pump(0.02)
    os.write(t.fd, b'\x1b[?0u\x1b[?62;22c')


def scene(name, commands):
    """vault.sh with its vaults replaced by ten open rooms (flat) and the commands"""
    f = os.path.join(HOME, name + '.sh')
    open(f, 'w').write('f=$1; shift\nsource <(head -n -1 "$f")\nnew_vault() { flat; %s; SCR=-1; camera; say "ten rooms"; REDRAW=1; }\nmain "$@"\n' % commands)
    return f


def resize(t, rows, cols):
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', rows, cols, 0, 0))
    t.screen.resize(rows, cols)
    t.screen.erase_in_display(2)                                # (only a redraw brings the picture back)


def main():
    signal.signal(signal.SIGINT, signal.SIG_DFL)                 # (a background job is started with Ctrl-C ignored)
    r = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
    check('-h: the usage', 'usage:' in r.stdout and '-v vault' in r.stdout and 'M the map' in r.stdout)
    for bad in (['-l', '4'], ['-v', '0'], ['-s', 'x'], ['-q']):
        r = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
        check('%s: the usage' % ' '.join(bad), 'usage:' in r.stdout)
    r = subprocess.run(['bash', SH], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    check('no terminal: says so', 'needs a terminal' in r.stdout and r.returncode == 1)
    t = start(cols=79, rows=24, tag='small')
    run(t, 1)
    check('79x24: too small, says so', 'at least 80x24' in screen(t))
    done(t)

    open(BEST, 'w').write('1234\n')
    t = start(['-g', '-s', '4'])
    until(t, lambda: 'Space - go down' in screen(t), 3)
    run(t, 0.1)
    s = screen(t)
    check('the title: the name on the wall, the keys (down to stop: -g), the best score', s.count('▓') > 50 and '↓ stop, duck' in s and
          'Space - go down into the vault' in s and 'best 1234' in s, '%d %s' % (s.count('▓'), s[:200]))
    poses, places = set(), set()
    end = time.time() + 13
    while time.time() < end:
        run(t, 0.03)
        a = top(t)
        if a:
            poses.add(re.sub(r'\d', '', a['p']))
            places.add((a['x'] // 32, a['y'] // 45))
    check('its runner goes round: running, jumping, climbing, striking, through both corridors',
          {'run', 'jump', 'climb', 'swing'} <= poses and {(k, j) for k in range(5) for j in (0, 1)} <= places, '%s %s' % (poses, sorted(places)))
    t.send(' ')
    ok = until(t, lambda: 'find the key' in screen(t), 2)
    a = top(t)
    check('Space: the first vault, three lives, fists, six hearts', ok and a['h'] == 6 and a['w'] == 1 and 'x3' in t.lines()[0] and
          t.lines()[0].count('♥') == 6 and '▓' not in screen(t), str(a))
    t.send('\x1b')
    check('Esc: the end, status 0, the terminal as it was', ended(t))
    done(t)

    plain = scene('plain', 'ladder_col 1; DOWN[1]=1; FEAT[7]=0; build_map')
    t = start(['-g'], sh=plain, tag='legacy')
    run(t, 1.2)
    t.send(' ')
    until(t, lambda: 'ten rooms' in screen(t), 2)
    t.send(ARROWS['R'])
    run(t, 0.4)
    x1 = top(t)['x']
    run(t, 0.4)
    x2 = top(t)['x']
    check('-g: right, pressed once: running, on and on', x2 > x1 + 15 and top(t)['p'].startswith('run'), '%d %d %s' % (x1, x2, top(t)))
    t.send(ARROWS['U'])
    ok = until(t, lambda: top(t)['s'] == 1 and top(t)['y'] < 80, 0.5)
    run(t, 0.7)
    check('up: a jump, and the run goes on after it', ok and top(t)['x'] > x2 + 30 and top(t)['y'] == 88, str(top(t)))
    t.send('s')
    run(t, 0.25)
    x1 = top(t)['x']
    run(t, 0.3)
    check('down: stopped', top(t)['x'] == x1 and top(t)['p'].startswith('stand'), str(top(t)))
    t.send(ARROWS['D'])
    ok = until(t, lambda: top(t)['p'] == 'crouch', 0.4)
    run(t, 1.2)
    check('down again: ducking, and up again after a while', ok and top(t)['p'].startswith('stand'), str(top(t)))
    t.send(' ')
    ok = until(t, lambda: top(t)['p'] in ('punch1', 'kick1'), 0.5)
    run(t, 0.5)
    check('Space: a blow', ok and top(t)['p'].startswith('stand'), str(top(t)))
    t.send('a')
    until(t, lambda: top(t)['x'] <= 46, 4)
    t.send('w')
    ok = until(t, lambda: top(t)['s'] == 2 and top(t)['p'].startswith('climb'), 0.8)
    ok = until(t, lambda: top(t)['y'] == 44 and top(t)['s'] == 0, 2.5) and ok
    check('A, then W at a ladder: up it, all the way, on one press', ok, str(top(t)))
    t.send('s')
    ok = until(t, lambda: top(t)['s'] == 2, 0.6) and until(t, lambda: top(t)['y'] == 88 and top(t)['s'] == 0, 2.5)
    check('S at its top: down again', ok, str(top(t)))
    t.send('m')
    run(t, 0.5)
    s = screen(t)
    check('M: the map, with you on it', '@' in s and 'M or Space - back' in s and '│' in s)
    t.send('m')
    run(t, 0.5)
    check('M again: back', 'M or Space' not in screen(t) and len(dots(t)) > 12, '%d %s' % (len(dots(t)), top(t)))
    t.send('p')
    run(t, 0.4)
    f1 = top(t)['f']
    run(t, 0.6)
    check('P: stopped, all still', 'stopped' in screen(t) and top(t)['f'] == f1)
    t.send('p')
    run(t, 0.4)
    check('P again: on', 'stopped' not in screen(t) and top(t)['f'] > f1)
    n1 = len([1 for y, x in dots(t) if 35 + top(t)['x'] // 2 - 12 < x < 35 + top(t)['x'] // 2 + 12 and y > 12])
    resize(t, 48, 160)
    run(t, 1.2)
    n2 = len([1 for y, x in dots(t) if top(t)['x'] - 24 < x < top(t)['x'] + 24 and y > 25])
    check('resized to 160x48: all drawn twice as large, the figure too', n2 > 2.2 * n1 and max(y for y, x in dots(t)) > 40, '%d %d' % (n1, n2))
    resize(t, 24, 150)
    run(t, 1.0)
    check('and back', 0 < max(y for y, x in dots(t)) < 24 and top(t).get('p', '') != '')
    t.send('\x03')
    check('Ctrl-C: the end, the terminal as it was', ended(t, status=False))
    done(t)

    t = start(['-8'], sh=plain, tag='kitty')
    kitty(t)
    run(t, 1.0)
    check('the kitty keyboard protocol asked and set; no stop key shown; -8: 256 colours only', b'\x1b[>11u' in t.raw and
          '↓ stop' not in screen(t) and b'38;5;' in t.raw and b';2;' not in t.raw)
    t.send('\x1b[32u\x1b[32;1:3u')
    until(t, lambda: 'ten rooms' in screen(t), 2)
    x0 = top(t)['x']
    t.send('\x1b[100u')                                         # d held
    run(t, 0.4)
    x1 = top(t)['x']
    t.send('\x1b[100;1:2u')
    run(t, 0.3)
    x2 = top(t)['x']
    t.send('\x1b[1;1A')                                         # and up: a running jump
    ok = until(t, lambda: top(t)['s'] == 1, 0.4)
    t.send('\x1b[1;1:3A')
    run(t, 0.7)
    x3 = top(t)['x']
    t.send('\x1b[100;1:3u')                                     # let go
    run(t, 0.25)
    x4 = top(t)['x']
    run(t, 0.4)
    check('D held: running, through the repeats and a jump; let go: stopped', x1 > x0 + 12 and x2 > x1 + 12 and ok and x3 > x2 + 25 and
          top(t)['x'] == x4 < x3 + 12, '%d %d %d %d %d %d' % (x0, x1, x2, x3, x4, top(t)['x']))
    t.send('\x1b[1;1D')                                         # the left arrow held, to the ladder
    until(t, lambda: top(t)['x'] <= 44, 4)
    t.send('\x1b[1;1:3D')
    run(t, 0.3)
    t.send('\x1b[1;1A')
    run(t, 0.6)
    y1 = top(t)['y']
    t.send('\x1b[1;1:3A')
    run(t, 0.2)
    y2 = top(t)['y']
    run(t, 0.3)
    check('up held on a ladder: climbing; let go: hanging there', 50 < y2 <= y1 < 80 and top(t)['y'] == y2 and top(t)['s'] == 2, '%s %s %s' % (y1, y2, top(t)))
    t.send('\x1b[27u')
    ok = ended(t)
    check('Esc by the protocol: the end, the protocol given back', ok and t.raw.rfind(b'\x1b[<u') > t.raw.rfind(b'\x1b[>11u'))
    done(t)

    last = scene('last', 'FEAT[5]=1; build_map; ((HX = 2 * Q, HX = 30 * Q, FEAT[6] = 1, HP = 2, LIVES = 1, SCORE = 5678)); FEAT[5]=0; build_map; points 1')
    open(BEST, 'w').write('10\n')
    t = start(['-g', '-s', '7'], tag='over', sh=last)
    run(t, 1.2)
    t.send(' ')
    until(t, lambda: 'ten rooms' in screen(t), 2)
    t.send(ARROWS['R'])
    ok = until(t, lambda: top(t).get('p') == 'die3', 3)
    ok = until(t, lambda: 'T H E   E N D' in screen(t), 4) and ok
    check('the last life lost on the spikes: he falls, then T H E   E N D and the score', ok and 'score 5679' in screen(t), screen(t)[:300])
    ok = until(t, lambda: 'Space - again' in screen(t), 4)
    check('... then Space - again; the best score kept in ~/.vault', ok and open(BEST).read().strip() == '5679')
    t.send(' ')
    run(t, 0.6)
    check('Space: a new game', 'T H E' not in screen(t) and top(t)['h'] == 2, str(top(t)))
    t.send('\x1b')
    ended(t)
    done(t)

    # the same keys in the game and in the test mode: the same end
    keys = ['', *['r'] * 30, *['ru'] * 6, *['r'] * 20, *['A'] * 25, *['l'] * 40, *['u'] * 60, *['d'] * 60, *['r'] * 80]
    kf = os.path.join(HOME, 'keys')
    open(kf, 'w').write('\n'.join(keys) + '\n')
    out = subprocess.run(['bash', SH], input='seed 21\nnew 1\nquiet 1\n' + ''.join('f 1 %s\n' % k for k in keys) + 'get SEED\n', capture_output=True, text=True,
                         env=dict(os.environ, VAULT_TEST='1')).stdout.strip().split('\n')
    v = out[-2].split('|')[1].split()
    want = (int(v[0]) // 16, int(v[1]) // 16, int(v[6]), int(out[-1].split()[1]))
    t = start(['-s', '21', '-g'], tag='keys', env={'VAULT_KEYS': kf})
    run(t, 2)
    t.send(' ')
    ended(t, 30)                                                # (it ends with the keys)
    m = TOP.findall(t.raw.decode('utf-8', 'replace'))[-1]
    a = tuple(int(m[k]) for k in (2, 3, 5, 10))
    check('the same seed and keys on the screen and in the test mode: the same place, hearts and luck', a == want, '%s %s' % (a, want))
    m = re.search(rb'frames (\d+), bash\'s own time (\d+) us a frame, the longest (\d+), late (\d+)', t.raw)
    print('     (%s frames, %s us of bash each, the longest %s us, %s later than 33 ms)' % tuple(x.decode() for x in m.groups()) if m else '     (no statistics)')
    done(t)

    t = Terminal(['bash', '--norc', '-i'], tag='v-shell', cols=150, env=ENV)      # Ctrl-Z and fg, from a shell
    run(t, 0.5)
    t.send('bash %s -g\r' % SH)
    run(t, 1.5)
    t.send(' ')
    run(t, 0.8)
    mark = len(t.raw)
    t.send('\x1a')
    run(t, 0.6)
    check('Ctrl-Z: the shell, its screen back, the cursor seen', not t.screen.cursor.hidden and b'\x1b[?1049l' in t.raw[mark:])
    t.send('fg\r')
    run(t, 1.0)
    check('fg: the game drawn again, the cursor hidden', t.screen.cursor.hidden and '♥' in t.lines()[0] and len(dots(t)) > 20)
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
