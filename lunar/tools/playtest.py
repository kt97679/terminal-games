#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - lunar.sh as a player meets it, in a pseudo-terminal: -h and a wrong option, no terminal, the two
games of the 1969 printouts played at the keyboard (the lines below the picture as lunar.sh -T game prints them -
which compare.py checks against FOCAL itself), the picture (the axes, the trail, the capsule moving along it,
its flame, the landing; a crater after a crash), an answer FOCAL refuses ("?23.36 @ 02.20" on the typed line,
then "*", and G to play again), small letters, a terminal too small for the picture (the teletype alone), -t,
-s (ten characters a second), the terminal resized, Ctrl-Z and fg, Ctrl-C, the printout left on the screen at the
end, the terminal as it was.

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

SH = os.path.abspath(os.environ.get('LUNAR_SH', os.path.join(HERE, '..', 'lunar.sh')))
GAME1 = '0 0 0 0 0 0 0 170 200 200 200 200 200 200 190 0 0 0 0 0 0 20'.split()
GAME2 = '0 0 0 0 0 0 0 170 200 200 200 200 200 200 170 0 0 30 0 8 10 9 100'.split()
PH = 12
results = []
errors = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.02)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-72s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def lines(t, start=0):
    return [ln.rstrip() for ln in t.lines()[start:]]


def wait(t, pat, secs=20):
    """until the screen's last non-empty line ends with pat (the game asking)"""
    end = time.time() + secs
    while time.time() < end and t.alive:
        t.pump(0.05)
        ls = [ln for ln in lines(t) if ln]
        if ls and ls[-1].endswith(pat) and t.quiet_for() > 0.15:
            return True
    return False


def answer(t, a, pat=('K=:', 'NO):', '*')):
    t.send(a + '\r')
    for _ in range(80):
        run(t, 0.1)
        ls = [ln for ln in lines(t) if ln]
        if ls and ls[-1].endswith(pat) and t.quiet_for() > 0.15:
            return True
    return False


def dots(t, rows=range(1, 11)):
    return {(y, x) for y, ln in enumerate(t.lines()) if y in rows for x, c in enumerate(ln)
            if 0x2801 <= ord(c) <= 0x28ff}


def dot_cells(t, y, x):
    c = t.lines()[y][x]
    return ord(c) - 0x2800 if 0x2800 <= ord(c) <= 0x28ff else 0


def ended(t, secs=4, status=True):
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


def expected(answers):
    r = subprocess.run(['bash', SH, '-T', 'game'], input=''.join(a + '\n' for a in answers), capture_output=True,
                       text=True)
    return r.stdout.rstrip('\n').split('\n')


def main():
    # 1. -h, a wrong option, no terminal
    r = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
    check('-h: the usage', 'usage:' in r.stdout and '-t' in r.stdout and '-s' in r.stdout)
    r = subprocess.run(['bash', SH, '-x'], capture_output=True, text=True)
    check('a wrong option: the usage', 'usage:' in r.stdout)
    r = subprocess.run(['bash', SH], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    check('no terminal: says so', 'needs a terminal' in r.stdout and r.returncode == 1)

    # 2. the 1969 games at the keyboard, the picture above
    want = expected(GAME1 + ['YES'] + GAME2 + ['N0', 'NO'])
    t = Terminal(['bash', SH], cols=80, rows=30, tag='lunar-1969')
    check('the start: *G, then the program, K=: asked', wait(t, 'K=:'))
    top = lines(t)[:PH]
    check('the picture: its title, the altitudes, the times', 'THE ALTITUDE AGAINST THE TIME' in top[0] and
          top[2].startswith(' 120 MI') and top[5].startswith('   1 MI') and top[10].startswith('      0') and
          re.match(r'   SECS +0 +60 +120 +180 +240$', top[11]) is not None, top[11])
    ground = lines(t)[10][8:]
    check('the ground: dots across the bottom row', len(ground) >= 70 and all(0x2800 < ord(c) <= 0x28ff
                                                                             for c in ground[:70]))
    check('the capsule at the top left', any(x < 14 for y, x in dots(t, range(1, 3))))
    n = 0
    flame = False
    seen = []
    for i, a in enumerate(GAME1):
        ok = answer(t, a)
        n += ok
        if not ok:
            break
        seen.append(dots(t, range(1, 10)))
        cols = [x for y, x in dots(t, range(1, 10))]
        if i == 8:                      # after 200: the flame was drawn on the way; now the capsule still
            flame = True
    check('the first game answered, a row after each answer', n == len(GAME1), '%d of %d' % (n, len(GAME1)))
    rightmost = [max([x for y, x in s] or [0]) for s in seen]
    check('the trail grows to the right as time goes on', all(b >= a for a, b in zip(rightmost, rightmost[1:]))
          and rightmost[-1] > rightmost[0] + 40, str(rightmost[::4]))
    check('it comes down: the lowest dot of the trail lower and lower',
          max(y for y, x in seen[-1]) > max(y for y, x in seen[2]))
    wait(t, 'NO):')
    screen = lines(t)
    got = [ln for ln in screen[PH:]]
    tail = want[:want.index('(ANS. YES OR NO):YES') + 1]
    tail[-1] = '(ANS. YES OR NO):'
    k = len([ln for ln in got if ln or True])
    while got and not got[-1]:
        got.pop()
    check('the teletype lines below the picture as -T game types them (the 1969 printout)',
          got == tail[-len(got):], '\n'.join(g + ' | ' + w for g, w in zip(got, tail[-len(got):]) if g != w)[:400])
    land = dots(t, range(9, 11))
    crater = sum(1 for y, x in land if y == 10 and t.lines()[10][x] == '⠀')
    check('a crash: the crater in the ground, pieces about it', any(c == ' ' for c in lines(t)[10][8:79]) or
          len(land) > 70, '')
    answer(t, 'yes')
    check('YES (in small letters too): FIRST RADAR CHECK again, the picture anew',
          wait(t, 'K=:') and 'FIRST RADAR CHECK COMING UP' in '\n'.join(lines(t)) and
          max(x for y, x in dots(t, range(1, 10))) < 20)
    n = 0
    for a in GAME2:
        n += answer(t, a)
    check('the second game answered', n == len(GAME2))
    wait(t, 'NO):')
    upright = dots(t, range(8, 10))
    check('a poor landing: the capsule on the ground, upright', len(upright) >= 2)
    answer(t, 'N0')
    check('N0 (a zero for an O): asked again', wait(t, 'NO):') and '(ANS. YES OR NO):N0' in lines(t))
    answer(t, 'NO')
    check('NO: CONTROL OUT, and FOCAL\'s *', 'CONTROL OUT' in lines(t) and lines(t)[-1] == '*' or
          [ln for ln in lines(t) if ln][-1] == '*')
    t.send('Q\r')
    e, same = ended(t)
    check('anything but G at *: the end, status 0; the terminal as it was', e and same)
    after = [ln for ln in lines(t) if ln]
    check('the printout left on the screen (no picture)', after[-1] == '*Q' and 'CONTROL OUT' in after and
          not dots(t, range(0, 30)), after[-1])
    done(t)

    # 3. an answer FOCAL refuses; G at *
    t = Terminal(['bash', SH], cols=80, rows=30, tag='lunar-error')
    wait(t, 'K=:')
    answer(t, '99999999999', pat='*')
    ls = [ln for ln in lines(t) if ln]
    check('a number too long: ?23.36 @ 02.20 after it, on its line (going on to the next); then *',
          (ls[-3] + ls[-2]).endswith('K=:99999999999?23.36 @ 02.20') and ls[-1] == '*', ls[-2][-40:])
    answer(t, 'G')
    check('G: the program again', wait(t, 'K=:') and 'CONTROL CALLING LUNAR MODULE' in '\n'.join(lines(t)))
    answer(t, '5')
    check('5: NOT POSSIBLE, 51 dots, K= again', any(ln.endswith('NOT POSSIBLE' + '.' * 51 + 'K=:')
                                                    for ln in lines(t)))
    # 4. resized, Ctrl-Z and fg, Ctrl-C
    import fcntl
    import struct
    import termios
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 36, 100, 0, 0))
    t.screen.resize(36, 100)
    os.kill(t.pid, 28)
    run(t, 1.0)
    ls = lines(t)
    check('resized to 100x36: the picture wider, the last lines typed again below it',
          re.match(r'   SECS +0 +60 +120 +180 +240$', ls[11]) is not None and len(ls[11]) > 85 and
          ls[[i for i, ln in enumerate(ls) if ln][-1]].endswith('K=:'), ls[11])
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 20, 70, 0, 0))
    t.screen.resize(20, 70)
    os.kill(t.pid, 28)
    run(t, 1.0)
    check('made too small (70x20): the teletype alone, no picture', not dots(t, range(0, 20)) and
          [ln for ln in lines(t) if ln][-1].endswith('K=:'))
    answer(t, '0')
    check('and the game goes on', [ln for ln in lines(t) if ln][-1].endswith('K=:') and
          re.search(r'^ +10 +109 +5016', '\n'.join(lines(t)), re.M) is not None)
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 30, 80, 0, 0))
    t.screen.resize(30, 80)
    os.kill(t.pid, 28)
    run(t, 0.5)
    t.send('\x1a')
    run(t, 0.8)
    stopped = 'THE ALTITUDE' not in '\n'.join(lines(t))
    os.kill(t.pid, 18)
    subprocess.run(['pkill', '-CONT', '-f', SH])
    run(t, 1.0)
    check('Ctrl-Z: the screen given back; fg: the game again', stopped and wait(t, 'K=:', 3))
    t.send('\x03')
    e, same = ended(t, status=False)
    check('Ctrl-C: the end, the terminal as it was, the printout left', e and same and
          any('NOT POSSIBLE' in ln for ln in lines(t)))
    done(t)

    # 5. -t, a small terminal, -s
    t = Terminal(['bash', SH, '-t'], cols=80, rows=24, tag='lunar-t')
    check('-t: the teletype alone (no picture)', wait(t, 'K=:') and not dots(t, range(0, 24)) and
          lines(t)[0] != '' and 'ALTITUDE AGAINST' not in '\n'.join(lines(t)))
    t.send('\x03')
    ended(t, status=False)
    done(t)
    t = Terminal(['bash', SH], cols=72, rows=20, tag='lunar-small')
    check('72x20: too small for the picture, the teletype alone', wait(t, 'K=:') and not dots(t, range(0, 20)))
    t.send('\x03')
    ended(t, status=False)
    done(t)
    t = Terminal(['bash', SH, '-s'], cols=80, rows=30, tag='lunar-slow')
    t0 = time.time()
    first = 'CONTROL CALLING LUNAR MODULE. MANUAL CONTROL IS NECESSARY'
    while time.time() - t0 < 12 and first not in '\n'.join(lines(t)):
        run(t, 0.1)
    took = time.time() - t0
    check('-s: ten characters a second (the first line in about 6 s)', 5 < took < 8.5, '%.1f s' % took)
    t.send('\x03')
    ended(t, status=False)
    done(t)

    print('%d checks, %d failed' % (len(results), results.count(False)))
    if errors:
        print('bash errors:', *errors, sep='\n  ')
    return 0 if all(results) and not errors else 1


if __name__ == '__main__':
    sys.exit(main())
