#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - stado.sh as a player meets it, in a pseudo-terminal: -h and a wrong option, a terminal too small,
the title and its question, the rules, the two tables sliding right at the line's pace (4800 and 9600 baud), the
pen, a source switched on (the turtles it moves), a number out of range, letters (the runtime's warning), a
Cyrillic letter echoed, Delete; Ctrl-Z and fg; 0 and N, 0 and y - the end; Ctrl-C; the terminal as it was.

usage: playtest.py      (needs pyte)
"""
import os, re, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('STADO_SH', os.path.join(HERE, '..', 'stado.sh'))
ENV = {'HOME': tempfile.mkdtemp(prefix='stado-home-')}
results = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.01)


def send(t, s, secs=0.3):
    os.write(t.fd, s.encode())
    run(t, secs)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-62s %s' % ('ok  ' if ok else 'FAIL', name, info))


def wait_for(t, pred, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.01)
        if pred(t):
            return True
    return False


def text(t):
    return '\n'.join(t.lines())


def turtles(t):
    """the letters in the pen: {letter: (row, column)}"""
    found = {}
    for r, l in enumerate(t.lines()[2:16], 2):
        for c in range(2, 30, 2):
            if l[c] in 'ABCDEFGH':
                found[l[c]] = (r, c)
    return found


def slid(t):
    lines = t.lines()
    return lines[1][45:].startswith('ИСТОЧНИКИ ПРИТЯГИВАЮЩЕГО ИЗЛУЧЕНИЯ') and lines[14][52:60] == 'ЧЕРЕПАХИ'


def please(t):
    return t.lines()[19].startswith('PLEASE')


# 1. options
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h: usage', p.returncode == 0 and 'usage' in p.stdout and '-b baud' in p.stdout)
p = subprocess.run(['bash', SH, '-x'], capture_output=True, text=True)
check('a wrong option: usage', 'usage' in p.stdout)
t = Terminal(['bash', SH], tag='stado-small', env=ENV, rows=20, cols=70)
run(t, 1.0)
check('a small terminal: refused', 'at least 80x24' in text(t))
t.wait_exit(3)
t.cleanup()

# 2. the rules, a game, at 4800 baud, in a shell (for Ctrl-Z and fg)
t = Terminal(['bash', '--norc', '-i'], tag='stado', env=ENV)
run(t, 0.5)
t.send('bash %s; exit\r' % SH)
ok = wait_for(t, lambda t: 'ВАМ НУЖНА ИНСТРУКЦИЯ?[Y]' in text(t), 10)
lines = t.lines()
check('the title in Russian and the question', ok and 'АВТОР ИГРЫ              - А. Л. ПАЖИТНОВ' in lines[4]
      and 'ДДДДДДДДДДД' in text(t), repr(lines[4]))
send(t, 'y', 0.3)
check('a small y echoed as the KOI-7 keyboard sent it: Y', 'ИНСТРУКЦИЯ?[Y]Y' in text(t))
send(t, '\r', 0)
ok = wait_for(t, lambda t: '<BK>' in text(t), 10)
check('Return: the rules', ok and 'ВЫ ПАСЕТЕ ЭЛЕКТРИЧЕСКИХ ЧЕРЕПАХ В КВАДРАТНОМ ЗАГОНЕ' in text(t))
send(t, '7\r', 0)
ok = wait_for(t, lambda t: 'ИСТОЧНИКИ ПРИТЯГИВАЮЩЕГО ИЗЛУЧЕНИЯ' in text(t), 5)
t0 = time.time()
ok = ok and wait_for(t, lambda t: t.lines()[1][45:].startswith('ИСТОЧНИКИ'), 10)
t1 = time.time()
ok = ok and wait_for(t, slid, 10)
t2 = time.time()
# from the table's title on the screen: the rest of it (241 characters) and 45 steps of 25 characters (1366: 2.85 s
# at 4800 baud); then CR LF, the second table (363) and 38 steps of 25 (1315: 2.74 s)
check('a digit: the first table, then it slides right at the line\'s pace', ok and abs(t1 - t0 - 2.85) < 0.3,
      '%.2f s (the line: 2.85)' % (t1 - t0))
check('then the second', ok and abs(t2 - t1 - 2.74) < 0.3, '%.2f s (2.74)' % (t2 - t1))
ok = wait_for(t, please, 5)
lines = t.lines()
check('the pen, the score, PLEASE', ok and lines[1][:31] == '=' * 31 and lines[16][:31] == '=' * 28 + '+==' and
      all(lines[r][0] == '!' and lines[r][30] == '!' for r in range(2, 16)) and len(turtles(t)) == 8 and
      lines[0].startswith('ВЫИГРАНО: 0   ПРОПУЩЕНО: 0'), repr(lines[0]))
before = turtles(t)
send(t, '5\r', 1.5)
after = turtles(t)
moved = [k for k in before if before[k] != after.get(k)]
check('5: of A C E G those that see the bottom go down a row', moved and set(moved) <= set('ACEG') and
      all(after[k] == (before[k][0] + 1, before[k][1]) for k in moved), '%s' % moved)
send(t, '9\r', 1.0)
check('9: ???????', t.lines()[20].startswith('???????') and please(t), repr(t.lines()[20]))
send(t, 'abc\r', 1.5)
lines = t.lines()
check("letters: the runtime's warning, then ???????", 'WARNING: ILLEGAL VALUE FOR INTEGER' in text(t) and
      ' PROGRAM COUNTER: 10624' in text(t) and '???????' in text(t), repr(lines[21]))
send(t, 'ы', 0.5)
check('a Cyrillic letter echoed as the terminal showed it', t.lines()[19][7:8] == 'Ы', repr(t.lines()[19][:12]))
send(t, '\x7f2', 0.5)
check('Delete takes it back', t.lines()[19][7:9] == '2 ', repr(t.lines()[19][:12]))
before = turtles(t)
send(t, '\r', 1.5)
after = turtles(t)
moved = [k for k in before if before[k] != after.get(k)]
check('2: of E F G H those that see the top go up', moved and set(moved) <= set('EFGH') and
      all(after[k] == (before[k][0] - 1, before[k][1]) for k in moved), '%s' % moved)
send(t, '\x1a', 0.6)
t.send('clear; fg\r')
run(t, 2.0)
lines = t.lines()
check('Ctrl-Z and fg: the screen drawn again, Russian too', lines[16][:31] == '=' * 28 + '+==' and
      lines[1][45:].startswith('ИСТОЧНИКИ') and turtles(t) == after)
send(t, '0\r', 1.0)
check('0: the question', t.lines()[19].startswith('ХОТИТЕ ЗАКОНЧИТЬ ПАРТИЮ?[Y]'))
send(t, 'n\r', 1.0)
check('N: the game goes on', please(t))
send(t, '0\r', 1.0)
send(t, 'y\r', 1.0)
run(t, 1.0)
t.send('exit\r')
check('0 and y: the end, the terminal as it was', t.wait_exit(5) is not None and t.terminal_restored())
t.cleanup()

# 3. 9600 baud: the slides twice as fast; Ctrl-C
t = Terminal(['bash', SH, '-b', '9600'], tag='stado-9600', env=ENV)
wait_for(t, lambda t: 'ВАМ НУЖНА ИНСТРУКЦИЯ?[Y]' in text(t), 10)
send(t, 'N\r', 0)
ok = wait_for(t, lambda t: 'ИСТОЧНИКИ ПРИТЯГИВАЮЩЕГО ИЗЛУЧЕНИЯ' in text(t), 5)
t0 = time.time()
ok = ok and wait_for(t, lambda t: t.lines()[1][45:].startswith('ИСТОЧНИКИ'), 10)
check('9600 baud: the first slide in half the time', ok and abs(time.time() - t0 - 1.42) < 0.2,
      '%.2f s (1.42)' % (time.time() - t0))
wait_for(t, please, 5)
t.send('\x03')
check('Ctrl-C: the end', t.wait_exit(5) is not None)
check('the terminal as it was', t.terminal_restored())
t.cleanup()

print('all %d passed' % len(results) if all(results) else '%d of %d failed' % (results.count(False), len(results)))
sys.exit(0 if all(results) else 1)
