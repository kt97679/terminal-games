#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - tet85.sh as a player meets it, in a pseudo-terminal: -h and a wrong option, a terminal too small;
with -o (the original's way): the title (its Russian line, its letters changing at the line's pace), a key, the
level asked, the glass and the status, the cursor seen; a piece falling at level 0's pace at 4800 baud; 7 9 8 and
the arrows; 1 (look ahead), 0 (the help erased), 4 (faster); a drop; Ctrl-Z and fg; drops to the end - the name
asked, echoed as capitals, the table, Y typed into a line and the next game's level with Return; ~/.tet85 kept.
Smoothed (the default): the cursor hidden but at the questions, the title's letters changing all at once at the
line's pace, a key ending the title at once; the same pace of the fall; keys taken as typed, a move drawn at once,
the piece never half drawn; a drop and the next piece at the fall's pace; Ctrl-Z and fg; 9600 baud and no limit:
the pace; Ctrl-C, the terminal as it was, the cursor seen again.

usage: playtest.py      (needs pyte)
"""
import os, re, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('TET85_SH', os.path.join(HERE, '..', 'tet85.sh'))
HOME = tempfile.mkdtemp(prefix='tet85-home-')
ENV = {'HOME': HOME}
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


def piece(t):
    """the falling piece: (its top row, its leftmost column) - the top '[]' in the glass - or None"""
    lines = t.lines()
    for r in range(1, 21):
        g = lines[r][27:47]
        if '[]' in g:
            return r, 27 + g.index('[]')
    return None


def steady(t):
    """the piece as it stands between two moves: (its top row, its leftmost column in its four rows)"""
    while True:
        p = piece(t)
        run(t, 0.05)
        if p and p == piece(t):
            lines = t.lines()
            return p[0], min(27 + lines[r][27:47].index('[]') for r in range(p[0], min(p[0] + 4, 21))
                             if '[]' in lines[r][27:47])


def pace(t, rows):
    """rows a second the piece falls: the time a new piece takes from one row to another so many rows down"""
    wait_for(t, lambda t: piece(t) is not None and piece(t)[0] <= 2, 30)
    r0 = steady(t)[0]
    while steady(t)[0] == r0:
        pass
    r1, t1 = steady(t)[0], time.time()
    while steady(t)[0] < r1 + rows:
        pass
    return (steady(t)[0] - r1) / (time.time() - t1)


# 1. options
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h: usage', p.returncode == 0 and 'usage' in p.stdout and '-b baud' in p.stdout and '-o' in p.stdout)
p = subprocess.run(['bash', SH, '-x'], capture_output=True, text=True)
check('a wrong option: usage', 'usage' in p.stdout)
t = Terminal(['bash', SH], tag='tet85-small', env=ENV, rows=20, cols=70)
run(t, 1.0)
check('a small terminal: refused', 'at least 80x24' in text(t))
t.wait_exit(3)
t.cleanup()

# 2. -o: a game at 4800 baud as the original's, in a shell (for Ctrl-Z and fg)
t = Terminal(['bash', '--norc', '-i'], tag='tet85', env=ENV)
run(t, 0.5)
t.send('bash %s -o; exit\r' % SH)
ok = wait_for(t, lambda t: 'AAAAAAAAA' in t.lines()[14], 10)
lines = t.lines()
check('the title: the author, the Russian line, TETRIS in A', ok and lines[17][25:].startswith('GAME BY PAJITNOV A.L.')
      and lines[18][25:].startswith('(C) ВЦ АН СССР. 1985') and lines[5][3:15] == '   AAAAAAAAA', repr(lines[18]))
t0 = time.time()
ok = wait_for(t, lambda t: 'BBBBBBBBB' in t.lines()[14], 5)
check('the next letter as the line sends the frame (760 characters)', ok and 1.3 < time.time() - t0 < 1.9,
      '%.2f s' % (time.time() - t0))
send(t, ' ', 0)
ok = wait_for(t, lambda t: t.lines()[7][15:].startswith("WHAT'S YOUR LEVEL? (0-9) - "), 5)
check('a key: the level asked', ok)
send(t, '0', 0)
ok = wait_for(t, lambda t: piece(t) is not None, 5)
lines = t.lines()
check('0: the glass, the help, the status', ok and all(lines[r][25:49] in ('<! . . . . . . . . . .!>',) or
                                                       '[]' in lines[r][25:49] for r in range(1, 21))
      and lines[21][25:49] == '<!====================!>' and lines[2][52:].startswith('7:LEFT  8:TURN  9:RIGHT')
      and lines[0].rstrip() == 'FULL LINES:  0' and lines[1].startswith('LEVEL:0'), repr(lines[:3]))
check('-o: the cursor seen, as on the VT52', not t.screen.cursor.hidden)
v = pace(t, 5)
check('level 0 at 4800 baud: a row in 60 + 275 character-times', abs(v - 1 / 0.698) < 0.1, '%.2f rows a second' % v)
p0 = steady(t)
send(t, '7', 0.9)
p1 = steady(t)
send(t, '\x1b[D', 0.9)
p2 = steady(t)
send(t, '9', 0.9)
send(t, '\x1b[C', 0.9)
p3 = steady(t)
check('7 and the left arrow left, 9 and the right arrow right', p1[1] == p0[1] - 2 and p2[1] == p1[1] - 2 and
      p3[1] == p2[1] + 4, '%s %s %s %s' % (p0, p1, p2, p3))
before = [l[27:47] for l in t.lines()[1:21]]
send(t, '8', 0.9)
send(t, '\x1b[A', 0.9)
check('8 and the up arrow: turns (the piece drawn anew)', [l[27:47] for l in t.lines()[1:21]] != before)
send(t, '1', 0.9)
lines = t.lines()
check('1: the next piece shown (rows 11-12)', '[]' in lines[11][16:24] + lines[12][16:24])
send(t, '1', 0.9)
lines = t.lines()
check('1 again: hidden', lines[11][16:24].strip() == '' and lines[12][16:24].strip() == '')
send(t, '0', 0.9)
check('0: the help erased', t.lines()[2][52:].strip() == '' and t.lines()[5][52:].strip() == '')
send(t, '4', 0.9)
check('4: the level not shown yet (the status is written as a piece lands)', t.lines()[1].startswith('LEVEL:0'))
send(t, ' ', 1.5)
lines = t.lines()
check('space: dropped to the bottom', '[]' in lines[20][27:47] or '[]' in lines[19][27:47], repr(lines[20]))
check('and the status: the next level', lines[1].startswith('LEVEL:1'), repr(lines[1]))

send(t, '\x1a', 0.6)
t.send('clear; fg\r')
run(t, 1.5)
lines = t.lines()
check('Ctrl-Z and fg: the screen drawn again', lines[21][25:49] == '<!====================!>'
      and lines[0].startswith('FULL LINES:'))
for k in range(40):                                 # drops (5, the down arrow) till the glass is full
    if 'NAME?' in text(t):
        break
    send(t, '5' if k % 2 else '\x1b[B', 0.8)
ok = wait_for(t, lambda t: t.lines()[15].startswith("WHAT'S YOUR NAME?"), 20)
check('the glass full: the name asked', ok)
send(t, 'tester\x7f\x7fER', 0.8)
check('the name echoed as typed, as capitals, Delete taking one back', t.lines()[15].startswith("WHAT'S YOUR NAME?TESTER"),
      repr(t.lines()[15]))
send(t, '\r', 1.5)
lines = t.lines()
m = re.match(r'TESTER {11}1 +(\d+)$', lines[0].rstrip())
check('the table: the name, the level, the score', m is not None, repr(lines[0]))
check('the question', lines[1].startswith('ONCE MORE? (Y/N) - '), repr(lines[1]))
send(t, 'y\r', 1.5)
ok = wait_for(t, lambda t: t.lines()[7][15:].startswith("WHAT'S YOUR LEVEL? (0-9) - "), 5)
check('y and Return: the level asked again', ok)
send(t, '2', 0.8)
check('the level typed into a line now, echoed, the game not started', t.lines()[7][15:].rstrip() ==
      "WHAT'S YOUR LEVEL? (0-9) - 2" and piece(t) is None, repr(t.lines()[7]))
send(t, '\r', 0)
ok = wait_for(t, lambda t: piece(t) is not None, 5)
check('Return: the game, at level 2', ok and t.lines()[1].startswith('LEVEL:2'), repr(t.lines()[1]))
v = pace(t, 6)
check('level 2: a row in 60 + 215 character-times', abs(v - 1 / 0.573) < 0.12, '%.2f rows a second' % v)
t.send('\x03')
run(t, 1.0)
t.send('exit\r')
t.wait_exit(5)
check('Ctrl-C: the end, the terminal as it was', t.terminal_restored())
t.cleanup()
table = open(os.path.join(HOME, '.tet85')).read().split()
check('~/.tet85: the table kept (400 bytes)', len(table) == 400 and bytes(int(x) for x in table[:16]) ==
      b'TESTER          ' and int(table[16]) == 1)

# 3. smoothed, the default: in a shell too
def cells(t):
    return sum(t.lines()[r][27:47].count('[]') for r in range(1, 21))


t = Terminal(['bash', '--norc', '-i'], tag='tet85-smooth', env=ENV)
run(t, 0.5)
t.send('bash %s; exit\r' % SH)
ok = wait_for(t, lambda t: 'AAAAAAAAA' in t.lines()[14], 10)
check('smoothed: the title, the cursor hidden', ok and t.screen.cursor.hidden)
t0, mixed, at = time.time(), False, None
while time.time() - t0 < 2.5 and at is None:
    t.pump(0.005)
    letters = {c for l in t.lines()[5:15] for c in l if c.isalpha()}
    mixed = mixed or len(letters) > 1
    if 'B' in letters:
        at = time.time() - t0
check("the next letter all at once, at the line's pace (760 characters)", not mixed and at and 1.3 < at < 1.9,
      '%s s, mixed %s' % (at and round(at, 2), mixed))
t0 = time.time()
send(t, ' ', 0)
ok = wait_for(t, lambda t: t.lines()[7][15:].startswith("WHAT'S YOUR LEVEL? (0-9) - "), 2)
check('a key: the level asked at once, the cursor seen there', ok and time.time() - t0 < 0.3 and
      not t.screen.cursor.hidden and t.screen.cursor.y == 7 and t.screen.cursor.x == 42, '%.2f s' % (time.time() - t0))
send(t, '0', 0)
ok = wait_for(t, lambda t: piece(t) is not None, 5)
check('0: the game, the cursor hidden', ok and t.screen.cursor.hidden)
v = pace(t, 5)
check('level 0: the same pace, a row in 60 + 275 character-times', abs(v - 1 / 0.698) < 0.1, '%.2f rows a second' % v)
p0 = steady(t)
t0 = time.time()
send(t, '7', 0)
ok = wait_for(t, lambda t: piece(t) is not None and steady(t)[1] == p0[1] - 2, 1)
dt = time.time() - t0
check('7: the piece left at once, not at the next row', ok and dt < 0.15, '%.3f s' % dt)
p0 = steady(t)
send(t, '9999', 0.25)
p1 = steady(t)
check('9 four times, quickly: four columns right (the keys taken as typed)', p1[1] == p0[1] + 8, '%s %s' % (p0, p1))
counts, t0 = set(), time.time()
k = 0
while time.time() - t0 < 2.0:
    t.pump(0.003)
    counts.add(cells(t))
    if time.time() - t0 > k * 0.15:
        os.write(t.fd, '7987'[k % 4].encode())
        k += 1
check('moving, turning and falling: the piece never half drawn (4 cells at every look)', counts == {4}, str(counts))
send(t, ' ', 0)
ok = wait_for(t, lambda t: '[]' in t.lines()[20][27:47] or '[]' in t.lines()[19][27:47], 0.3)
check('space: dropped at once', ok)
t0 = time.time()
ok = wait_for(t, lambda t: piece(t) is not None and piece(t)[0] <= 2, 2)
check('the next piece at the top', ok)
send(t, '\x1a', 0.6)
check('Ctrl-Z: the cursor seen in the shell', not t.screen.cursor.hidden)
t.send('clear; fg\r')
run(t, 1.5)
lines = t.lines()
check('fg: the screen drawn again, the cursor hidden', lines[21][25:49] == '<!====================!>' and
      lines[0].startswith('FULL LINES:') and t.screen.cursor.hidden)
for k in range(40):                                 # drops till the glass is full
    if 'NAME?' in text(t):
        break
    send(t, '5', 0.8)
ok = wait_for(t, lambda t: t.lines()[15].startswith("WHAT'S YOUR NAME?"), 20)
check('the glass full: the name asked, the cursor seen after it', ok and not t.screen.cursor.hidden and
      t.screen.cursor.y == 15 and t.screen.cursor.x == 17, '%d %d' % (t.screen.cursor.y, t.screen.cursor.x))
send(t, 'sm\x7fMOOTH', 0.5)
check('the name echoed, Delete taking one back', t.lines()[15].startswith("WHAT'S YOUR NAME?SMOOTH") and
      t.screen.cursor.x == 23, repr(t.lines()[15]))
send(t, '\r', 1.0)
q = [r for r, l in enumerate(t.lines()) if l.startswith('ONCE MORE? (Y/N) - ')]
check('the table and the question, the cursor after it', q and t.screen.cursor.y == q[0] and t.screen.cursor.x == 19
      and not t.screen.cursor.hidden, repr(t.lines()[:3]))
t.send('\x03')
run(t, 1.0)
t.send('exit\r')
t.wait_exit(5)
check('Ctrl-C: the end, the terminal as it was, the cursor seen', t.terminal_restored() and
      t.raw.rfind(b'\x1b[?25h') > t.raw.rfind(b'\x1b[?25l'))
t.cleanup()

# 4. 9600 baud and no limit, smoothed: the game's pace with the line's
for baud, secs in (('9600', 0.06 + 275 * 0.00104), ('0', 275 * 0.002083)):
    t = Terminal(['bash', SH, '-b', baud], tag='tet85-' + baud, env=ENV)
    wait_for(t, lambda t: 'AAAAAAAAA' in t.lines()[14], 10)
    send(t, ' ', 0)                                 # (a key more before the level is asked goes: the original's)
    wait_for(t, lambda t: t.lines()[7][15:].startswith("WHAT'S YOUR LEVEL?"), 5)
    send(t, '0', 0)
    wait_for(t, lambda t: piece(t) is not None, 5)
    v = pace(t, 6)
    check('-b %s: %.2f rows a second' % (baud, 1 / secs), abs(v - 1 / secs) < 0.2, '%.2f' % v)
    t.send('\x03')
    check('Ctrl-C: the end', t.wait_exit(5) is not None)
    check('the terminal as it was', t.terminal_restored())
    t.cleanup()

print('all %d passed' % len(results) if all(results) else '%d of %d failed' % (results.count(False), len(results)))
sys.exit(0 if all(results) else 1)
