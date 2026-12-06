#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - jj.sh as a player meets it, in a pseudo-terminal: -h and a wrong option, a terminal too small,
the first screen, a key to start, the level's screen (six floors, the spare jacks, the score), 9 7 8 and the
arrows walking and stopping, a jump that bumps the head on the bottom floor (a life gone), the frames a second at
4800 and 9600 baud against the line's, five lives gone - the name asked, typed, the hall of fame, the question, N
- the end, jjack's table kept in ~/.jjack and shown in the next game; Ctrl-Z and fg, Ctrl-C, the terminal as it
was.

usage: playtest.py      (needs pyte)
"""
import os, re, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('JJ_SH', os.path.join(HERE, '..', 'jj.sh'))
HOME = tempfile.mkdtemp(prefix='jj-home-')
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
    print('%s %-58s %s' % ('ok  ' if ok else 'FAIL', name, info))


def jack(t):
    """Jack's column and the screen row of his feet (the floors at rows 0, 4, ... 20), or None"""
    lines = t.lines()
    for r in range(23, -1, -1):
        m = re.search(r'[ji] ?[ji]|jj|ii', lines[r][:70])
        if m and r % 4 != 0:
            return m.start(), r
    return None


def wait_for(t, pred, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.01)
        if pred(t):
            return True
    return False


# 1. options
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h: usage', p.returncode == 0 and 'usage' in p.stdout and '-b baud' in p.stdout)
p = subprocess.run(['bash', SH, '-x'], capture_output=True, text=True)
check('a wrong option: usage', 'usage' in p.stdout)
t = Terminal(['bash', SH], tag='jj-small', env=ENV, rows=20, cols=70)
run(t, 1.0)
check('a small terminal: refused', 'at least 80x24' in '\n'.join(t.lines()))
t.wait_exit(3)
t.cleanup()

# 2. a game at 4800 baud (in a shell, for Ctrl-Z and fg); ~/.jjack with one player at -1 points, so that a game
# of none gets in (the original puts a new name above a lower score only)
table = bytearray(484)
table[22:25] = b'Old'
table[18], table[20:22] = 1, (-1).to_bytes(2, 'little', signed=True)
table[42:44] = (-1).to_bytes(2, 'little', signed=True)
open(os.path.join(HOME, '.jjack'), 'w').write(' '.join(str(b) for b in table) + '\n')
t = Terminal(['bash', '--norc', '-i'], tag='jj', env=ENV)
run(t, 0.5)
t.send('bash %s; exit\r' % SH)
wait_for(t, lambda t: 'all other - JUMP !' in '\n'.join(t.lines()), 10)
lines = t.lines()
check('the first screen', lines[0].startswith('HELPFOOL ASSISTANT (nry)') and 'invites you to JUMPING JACK' in lines[9]
      and 'Control: 7 - left,' in lines[16] and 'all other - JUMP !' in lines[19])
send(t, ' ', 0)
ok = wait_for(t, lambda t: jack(t) is not None and t.lines()[21][73:80].strip() == '0' and
             sum(l.count('/#\\') for l in t.lines()) == 5, 10)
lines = t.lines()
check("a key: the level's screen", ok and all(lines[r].count('=') > 60 for r in range(0, 24, 4))
      and sum(l.count('/#\\') for l in lines) == 5, '%s' % (jack(t),))
check('the spare jacks: four, at the right', [lines[r][74:77] for r in (2, 6, 10, 14)] == ['/#\\'] * 4)
x0 = jack(t)[0]
send(t, '9', 1.0)
x1 = jack(t)[0]
send(t, '8', 0.6)
x2 = jack(t)[0]
send(t, '', 0.6)
check('9 walks right, 8 stops', x1 > x0 + 3 and abs(jack(t)[0] - x2) <= 1, '%d %d %d %d' % (x0, x1, x2, jack(t)[0]))
send(t, '7', 1.0)
x3 = jack(t)[0]
send(t, '\x1b[C', 1.0)
x4 = jack(t)[0]
send(t, '\x1b[B', 0.6)
x5 = jack(t)[0]
send(t, '', 0.6)
check('7 and the arrows: left, right, the down arrow stops', x3 < x2 - 3 and x4 > x3 + 3 and abs(jack(t)[0] - x5) <= 1,
      '%d %d %d' % (x3, x4, jack(t)[0]))

n0 = len(t.chunks)
run(t, 3.0)
frames = sum(c[1].count(b'\x1b[H') for c in t.chunks[n0:])   # ESC H ends every frame
chars = 48                                                     # a frame with two gaps: 48 characters
check('4800 baud: frames a second as the line sends them', abs(frames / 3 - 4800 / 10 / chars) < 2.5,
      '%.1f a second (the line: %.1f)' % (frames / 3, 4800 / 10 / chars))
gone = sum(l.count('/#\\') for l in t.lines()[:20])
send(t, '\x1b[A', 0)                                           # no gap over him: the head bumped - a life
ok = wait_for(t, lambda t: sum(l.count('/#\\') for l in t.lines()[:20]) < gone, 20)
check('the up arrow: a jump; on the bottom floor a bump costs a life', ok)
wait_for(t, lambda t: jack(t) is not None and jack(t)[1] == 23, 20)
run(t, 1.0)

send(t, '\x1a', 0.6)
t.send('clear; fg\r')
run(t, 1.5)
lines = t.lines()
check('Ctrl-Z and fg: the screen drawn again', all(lines[r].count('=') > 60 for r in range(0, 24, 4)))
run(t, 1.0)
x6 = jack(t)
send(t, '9', 1.0)
check('and the game goes on', jack(t) and x6 and jack(t)[0] > x6[0] + 2, '%s %s' % (x6, jack(t)))
send(t, '8', 0.5)

for k in range(4):                                             # the other four lives
    wait_for(t, lambda t: jack(t) is not None and jack(t)[1] == 23 and 'name?' not in t.lines()[23], 30)
    run(t, 0.5)
    send(t, ' ', 0)
    wait_for(t, lambda t: "What's your name?" in t.lines()[23] or jack(t) is None or jack(t)[0] > 60, 40)
    wait_for(t, lambda t: "What's your name?" in t.lines()[23] or (jack(t) and jack(t)[0] < 60), 40)
ok = wait_for(t, lambda t: "What's your name?" in t.lines()[23], 60)
check('five lives gone: the name asked', ok)
send(t, 'Jack Tester\r', 1.5)
lines = t.lines()
check('the hall of fame: the name (cut at 10: the original\'s way), level, score',
      re.match(r'\s+1\s+Jack Teste\s+0\s+0$', lines[1].rstrip()) is not None, repr(lines[1].rstrip()))
check("and the one below: the old player at -1 dropped (the original's way)",
      re.match(r'\s+2\s+0\s+0$', lines[2].rstrip()) is not None, repr(lines[2].rstrip()))
ok = wait_for(t, lambda t: 'Yet another try ?' in t.lines()[23], 10)
check('the question', ok)
send(t, 'N', 1.5)
ok = wait_for(t, lambda t: '$' in t.lines()[23] or '$' in t.lines()[22], 5)   # (after fg, the shell's prompt)
check('N: the end', ok)
t.send('exit\r')
t.wait_exit(5)
check('the terminal as it was', t.terminal_restored())
t.cleanup()
table = open(os.path.join(HOME, '.jjack')).read().split()
check('~/.jjack: the table kept (484 bytes)', len(table) == 484 and bytes(int(x) for x in table[22:33]) == b'Jack Teste\0'
      and int(table[18]) == 2)

# 3. the next game: the table read; 9600 baud; Ctrl-C
t = Terminal(['bash', SH, '-b', '9600'], tag='jj-9600', env=ENV)
wait_for(t, lambda t: 'all other - JUMP !' in '\n'.join(t.lines()), 10)
send(t, ' ', 0)
wait_for(t, lambda t: jack(t) is not None, 10)
run(t, 1.0)
n0 = len(t.chunks)
run(t, 3.0)
frames = sum(c[1].count(b'\x1b[H') for c in t.chunks[n0:])
check('9600 baud: twice the frames', abs(frames / 3 - 9600 / 10 / chars) < 4,
      '%.1f a second (the line: %.1f)' % (frames / 3, 9600 / 10 / chars))
t.send('\x03')
check('Ctrl-C: the end', t.wait_exit(5) is not None)
check('the terminal as it was', t.terminal_restored())
t.cleanup()

print('all %d passed' % len(results) if all(results) else '%d of %d failed' % (results.count(False), len(results)))
sys.exit(0 if all(results) else 1)
