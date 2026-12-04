#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - kalah.sh as a player meets it, in a pseudo-terminal: -h, a small terminal, Cyrillic
and Latin answers, a line erased with backspace, a move against the machine, a wrong move, Ctrl-Z
and fg (the screen drawn again), the key after a game (and -n), Ctrl-C, the terminal left as it was.

usage: playtest.py      (needs pyte; the exit status is 0 when every check passes)
"""
import os, re, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('KALAH_SH', os.path.join(HERE, '..', 'kalah.sh'))
results = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.02)


def screen(t):
    return '\n'.join(l.rstrip() for l in t.lines())


def wait_text(t, text, secs=15):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.02)
        if re.search(text, screen(t)):
            return True
    return False


def send(t, s):
    os.write(t.fd, s.encode())


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-50s %s' % ('ok  ' if ok else 'FAIL', name, info))


# 1. -h, and a terminal too small
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h prints the options', p.returncode == 0 and '-n' in p.stdout and '-o' in p.stdout)
t = Terminal(['bash', SH], cols=79, rows=24, tag='kalah-small')
code = t.wait_exit(5)
check('a 79x24 terminal is refused', 'at least 80x24' in screen(t) and t.exit_code() == 1)
t.cleanup()

# 2. answers: Cyrillic, Latin, an erased letter; a person against the machine
t = Terminal(['bash', SH], tag='kalah-play')
check('the first question', wait_text(t, 'КТО ИГРАЕТ ЗА A\\?'))
send(t, 'x\x7fч\r')                                   # x erased, a small Cyrillic ч
check('ч after an erased x: a person plays A', wait_text(t, 'КТО ИГРАЕТ ЗА B\\?'))
send(t, 'm\r')
check('m: the machine plays B, its depth asked', wait_text(t, 'ГЛУБИНА ПРОСМОТРА ДЛЯ B'))
send(t, '2\r')
check('the question who goes first', wait_text(t, 'КТО ХОДИТ ПЕРВЫЙ'))
send(t, 'В\r')                                        # Cyrillic В was W: asked again
run(t, 0.5)
again = screen(t).count('КТО ХОДИТ ПЕРВЫЙ') == 2
send(t, 'а\r')                                        # Cyrillic а is A
check('В is not B (asked again), а is A', again and wait_text(t, 'A ХОДИТ :', 20))
check('the board and its 72 seeds', wait_text(t, r'B 6     6', 10))
send(t, 'x\r')
check('a letter for a move: Bad integer, asked again', wait_text(t, 'Bad integer'))
send(t, '3\r')
check('move 3: the machine answers', wait_text(t, 'B ХОДИТ :[1-6]', 20))
rows = t.lines()
check('A 3 is empty, A 4 has 7', 'A 3     0' in rows[4] and 'A 4     7' in rows[4], rows[4][:60])

# 3. Ctrl-C
wait_text(t, 'A ХОДИТ : *$', 10)
send(t, '\x03')
t.wait_exit(5)
check('Ctrl-C quits', not t.alive and t.exit_code() is not None, 'exit %r' % t.exit_code())
check('the terminal is as it was', t.terminal_restored())
check('no errors', not t.errors(), ' '.join(t.errors())[:200])
t.cleanup()

# 4. Ctrl-Z and fg in a shell: the screen comes back
t = Terminal(['bash', '--norc', '-i'], tag='kalah-shell')
run(t, 0.5)
t.send('bash %s\r' % SH)
wait_text(t, 'КТО ИГРАЕТ ЗА A')
send(t, 'Ч\r'); wait_text(t, 'ЗА B'); send(t, 'Ч\r'); wait_text(t, 'ПЕРВЫЙ'); send(t, 'B\r')
wait_text(t, 'B 6     6', 10)
before = t.lines()
send(t, '\x1a')
stopped = wait_text(t, 'Stopped|stopped', 5)
t.send('clear; fg\r')
run(t, 1.5)
check('Ctrl-Z stops it', stopped)
check('fg draws the board again', t.lines()[4:24] == before[4:24])
send(t, '2\r')
check('it plays on after fg', wait_text(t, 'B 2     0', 10))
send(t, '\x03')
run(t, 1)
t.send('echo back$((20 + 22))\r')
check('Ctrl-C after fg quits to the shell', wait_text(t, 'back42', 5))
t.send('exit\r')
t.wait_exit(5)
t.cleanup()

# 5. the end of a game waits for a key (the machine against itself, depth 1)
t = Terminal(['bash', SH], tag='kalah-wait')
for a in ('M', '1', 'M', '1', 'A'):
    wait_text(t, r'[-?] *$', 10)
    send(t, a + '\r')
    run(t, 0.3)
ended = False
end = time.time() + 120
while time.time() < end and not ended:
    t.pump(0.2)
    ended = t.quiet_for() > 3 and 'КАЛАХ A' in screen(t)
last = screen(t)
held = 'КАЛАХ A' in last and 'ИГРАЕТ' not in last
send(t, ' ')
check('the last board stays until a key, and says so', ended and held and 'НАЖМИТЕ ЛЮБУЮ КЛАВИШУ' in last)
check('then the next game', wait_text(t, 'КТО ИГРАЕТ ЗА A', 5))
send(t, '\x03')
t.wait_exit(5)
t.cleanup()

# 6. -n: the next game a second later, as in the original
t = Terminal(['bash', SH, '-n'], tag='kalah-nowait')
for a in ('M', '1', 'M', '1', 'A'):
    wait_text(t, r'[-?] *$', 10)
    send(t, a + '\r')
    run(t, 0.3)
wait_text(t, 'КАЛАХ B', 10)
t0 = time.time()
again = wait_text(t, r'КТО ИГРАЕТ ЗА A', 120)
check('-n: the questions come again without a key', again and time.time() - t0 > 3, '%.0f s' % (time.time() - t0))
send(t, '\x03')
t.wait_exit(5)
t.cleanup()

print('%d of %d failed' % (results.count(False), len(results)) if False in results else
      'all %d passed' % len(results))
sys.exit(0 if all(results) else 1)
