#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - patrul.sh as a player meets it, in a pseudo-terminal: -h, a small terminal, the title and the
class, the time going by itself at a DVK's pace, Latin and Cyrillic keys, an arrow key (the impulse drive),
Ctrl-Z and fg (the screen drawn again), Ctrl-C, the terminal left as it was.

usage: playtest.py      (needs pyte; the exit status is 0 when every check passes)
"""
import os, re, subprocess, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('PATRUL_SH', os.path.join(HERE, '..', 'patrul.sh'))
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


def time_left(t):
    m = re.search(r'ВРЕМЯ\.+ *(\d+)', screen(t))
    return int(m.group(1)) if m else None


def start(t):
    wait_text(t, 'НАЖМИТЕ ЛЮБУЮ КЛАВИШУ')
    send(t, 'x')
    wait_text(t, 'С В О Й   К Л А С С')
    run(t, 0.7)
    send(t, '1')
    return wait_text(t, 'ЭНЕРГИЯ', 20) and wait_text(t, 'О С Н О В Н О Й', 20)


p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h prints the options and keys', p.returncode == 0 and '-o' in p.stdout and 'phasers' in p.stdout)
t = Terminal(['bash', SH], cols=80, rows=23, tag='patrul-small')
t.wait_exit(5)
check('an 80x23 terminal is refused', 'at least 80x24' in screen(t) and t.exit_code() == 1)
t.cleanup()

t = Terminal(['bash', SH], tag='patrul-play')
check('the title, a key, the class, the main screen', start(t))
run(t, 1)
a, ta = time_left(t), time.time()
run(t, 4)
b, tb = time_left(t), time.time()
rate = (a - b) / (tb - ta) if a and b else 0
check('the time goes by itself (a unit a batch, about 0.5 s)', 0.8 < rate < 2.5, '%.2f a second' % rate)
send(t, 'м')
check('м (Cyrillic): the drives', wait_text(t, 'ИМПУЛЬСНЫЙ  ДВИГАТЕЛЬ', 5))
send(t, 'k')
check('k (Latin): the galaxy map', wait_text(t, 'К А Р Т А', 5))
send(t, '\x1b[C')
run(t, 1.5)
send(t, 'м')
wait_text(t, 'ИМПУЛЬСЫ :', 5)
s = screen(t)
check('an arrow key: the impulse drive spends an impulse', re.search(r'ИМПУЛЬСЫ : +9', s) or 'ТОРМОЖЕНИЕ' in s,
      re.search(r'ИМПУЛЬСЫ : +\d+', s).group(0) if re.search(r'ИМПУЛЬСЫ : +\d+', s) else '')
send(t, '\x03')
t.wait_exit(5)
check('Ctrl-C quits', not t.alive)
check('the terminal is as it was', t.terminal_restored())
check('no errors', not t.errors(), ' '.join(t.errors())[:200])
t.cleanup()

t = Terminal(['bash', '--norc', '-i'], tag='patrul-shell')
run(t, 0.5)
t.send('bash %s\r' % SH)
start(t)
run(t, 2)
send(t, '\x1a')
stopped = wait_text(t, 'Stopped|stopped', 5)
t.send('clear; fg\r')
check('Ctrl-Z stops it', stopped)
check('fg draws the screen again', wait_text(t, 'ЛОКАТОР БЛИЖНЕГО ОБЗОРА', 5) and wait_text(t, 'ЭНЕРГИЯ', 5))
v1 = time_left(t)
run(t, 2)
check('the time goes on after fg', (time_left(t) or 0) < (v1 or 0), '%s -> %s' % (v1, time_left(t)))
send(t, '\x03')
run(t, 1)
t.send('echo back$((20 + 22))\r')
check('Ctrl-C after fg quits to the shell', wait_text(t, 'back42', 5))
t.send('exit\r')
t.wait_exit(5)
t.cleanup()

print('%d of %d failed' % (results.count(False), len(results)) if False in results else
      'all %d passed' % len(results))
sys.exit(0 if all(results) else 1)
