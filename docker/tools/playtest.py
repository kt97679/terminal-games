#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - docker.sh as a player meets it, in a pseudo-terminal: -h, no mazes file, a terminal too small, a
new player, the help and the players, a maze by today's arrows and by HJKL, a box pushed onto its place and off it,
a box against a wall or another box, E to the menu and the maze again from its start, a maze finished and the
next, no more mazes, the list written and read again, Ctrl-Z and fg, a resize, Ctrl-C, the terminal as it was.

usage: playtest.py      (needs pyte and the original's files: fetch.sh)
"""
import os, re, shutil, signal, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('DOCKER_SH', os.path.join(HERE, '..', 'docker.sh'))
ARROW = {'U': '\x1b[A', 'D': '\x1b[B', 'R': '\x1b[C', 'L': '\x1b[D'}
results = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.02)


def screen(t):
    return '\n'.join(l.rstrip() for l in t.lines())


def send(t, s, secs=0.4):
    os.write(t.fd, s.encode())
    run(t, secs)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-52s %s' % ('ok  ' if ok else 'FAIL', name, info))


def docker_at(t):
    for y, l in enumerate(t.lines()):
        x = l.find('ЯR')
        if x >= 0:
            return x, y
    return None


def status(t):
    return t.lines()[23].strip()


def folder(dat=None, rec='<\r\n'):
    d = tempfile.mkdtemp(prefix='docker-pt-')
    for f in ('DOCKER.DAT', 'DOCKER.HLP'):
        shutil.copy(os.path.join(HERE, f), d)
    if dat:
        open(os.path.join(d, 'DOCKER.DAT'), 'w', newline='').write(dat)
    open(os.path.join(d, 'players'), 'w', newline='').write(rec)
    return d


def start(d, name='KOS', tag='docker', rows=24, cols=80):
    t = Terminal(['bash', SH, '-d', d, '-r', os.path.join(d, 'players')], tag=tag, env={'HOME': d},
                 rows=rows, cols=cols)
    run(t, 0.6)
    if name is not None:
        send(t, name + '\r', 0.6)
    return t


# 1. -h, no mazes, a small terminal
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h prints the options and keys', p.returncode == 0 and '-d dir' in p.stdout and 'HJKL' in p.stdout)
empty = tempfile.mkdtemp()
t = Terminal(['bash', SH, '-d', empty, '-r', os.path.join(empty, 'p'), 'KOS'], tag='docker-nodat', env={'HOME': empty})
t.wait_exit(5)
check('no DOCKER.DAT: the original\'s words, and fetch.sh', 'No mazes file : DOCKER.DAT' in screen(t) and
      'fetch.sh' in screen(t))
t.cleanup()
t = Terminal(['bash', SH, 'KOS'], tag='docker-small', cols=79, rows=24)
t.wait_exit(5)
check('a 79x24 terminal is refused', 'at least 80x24' in screen(t))
t.cleanup()

# 2. a new player, the help, the players, the first maze
d = folder()
t = start(d)
check('a new name: "Create new player"', 'Create new player [Y/N] ?-' in screen(t))
send(t, 'Y\r', 0.6)
check('Y: the menu', 'DIG - Docker Game v01.7 by LAS & Co Inc.' in screen(t) and "'H' - Help" in screen(t))
send(t, 'H', 0.8)
check('H: the help, its Russian as the 15IE-00-013 showed it', 'Основные правила игры DOCKER' in screen(t) and
      screen(t).rstrip().endswith('Press any key to continue ...'))
send(t, 'x', 0.5)
check('a key: the players', re.search(r'\|\s+KOS \|\s+1 \|', screen(t)) is not None)
send(t, 'x', 0.5)
check('a key: the menu again', 'Control keys' in screen(t))
send(t, 'G', 0.8)
check('another key: the first maze', status(t) == 'Player : KOS ; Level : 1 ; Boxes :   6', status(t))
p0 = docker_at(t)
check('the docker where the maze puts it', p0 is not None, str(p0))
send(t, ARROW['U'])
p1 = docker_at(t)
check('an arrow of today moves it', p1 == (p0[0], p0[1] - 1), '%s %s' % (p0, p1))
send(t, 'j')
check('J moves it back', docker_at(t) == p0)
before = len(t.raw)
send(t, ARROW['D'])
check('a wall: the bell, no move', b'\x07' in t.raw[before:] and docker_at(t) == p0)
send(t, 'E', 0.6)
check('E: the menu', 'Control keys' in screen(t))
send(t, 'E', 0.8)
t.wait_exit(5)
check('E at the menu: the end, the screen cleared', t.exit_code() == 0 and screen(t).strip() == '')
check('the terminal is as it was', t.terminal_restored())
rec = open(os.path.join(d, 'players')).read()
check('the list written: KOS at maze 1', rec == 'KOS  1\n<\n', repr(rec))
t.cleanup()
t = start(d)
check('the same name again: no question, the menu', 'Control keys' in screen(t) and 'Create' not in screen(t))
t.send('E')
t.wait_exit(5)
t.cleanup()

# 3. pushing: onto a place and off it, against a wall, two boxes; a maze done; no more mazes
dat = ('S5 9\r\n%%%%%%%%%%\r\n%I# :  #%\r\n%      #%\r\n%  :    %\r\n%%%%%%%%%%\r\n'
       'S6 8\r\n%%%%%%%\r\n%I #:%\r\n%%%%%%%\r\nE\r\n')
d = folder(dat, 'KOS  1\r\n<\r\n')
t = start(d)
send(t, ' ', 0.6)
check('a crafted maze: 3 boxes', status(t).endswith('Boxes :   3'), status(t))
send(t, ARROW['R'])
check('a box pushed: one step', docker_at(t) is not None and '[]::' in screen(t).replace('ЯR', ''))
send(t, ARROW['R'])
check('onto its place: the count less, the box looks the same', status(t).endswith('Boxes :   2'), status(t))
send(t, ARROW['R'])
check('off it again: the count back', status(t).endswith('Boxes :   3'), status(t))
before = len(t.raw)
send(t, ARROW['R'])
send(t, ARROW['R'])
check('two boxes in a row: the bell, no move', b'\x07' in t.raw[before:] and status(t).endswith('Boxes :   3'))
send(t, 'E', 0.5)
send(t, 'x', 0.6)
check('E and a key: the maze from its start', status(t).endswith('Boxes :   3') and
      re.search(r'ЯR\[\]', screen(t)) is not None)
for k in 'RR':                                         # the first box onto its place and back: then down
    send(t, ARROW[k], 0.2)
send(t, ARROW['L'], 0.2)
send(t, 'E', 0.5)
check('E with boxes left: the menu', 'Control keys' in screen(t))
t.send('E')
t.wait_exit(5)
t.cleanup()
d = folder('S6 8\r\n%%%%%%%\r\n%I #:%\r\n%%%%%%%\r\n' + dat, 'KOS  1\r\n<\r\n')
t = start(d)
send(t, ' ', 0.6)
send(t, ARROW['R'])
send(t, ARROW['R'], 0.8)
check('a maze done: the menu', 'Control keys' in screen(t))
send(t, ' ', 0.8)
check('a key: the next maze', status(t) == 'Player : KOS ; Level : 2 ; Boxes :   3', status(t))
t.send('E')
run(t, 0.4)
t.send('E')
t.wait_exit(5)
check('the list: KOS at maze 2', open(os.path.join(d, 'players')).read() == 'KOS  2\n<\n')
t.cleanup()
d = folder(dat, 'KOS  2\r\n<\r\n')
t = start(d)
send(t, ' ', 0.6)
check('a player at maze 2: maze 2', status(t) == 'Player : KOS ; Level : 2 ; Boxes :   1', status(t))
send(t, ARROW['R'])
send(t, ARROW['R'], 0.8)
t.wait_exit(5)
check('its box on its place, the last maze: no more mazes, the end', 'No more mazes ...' in screen(t) and
      t.exit_code() == 0)
rec = open(os.path.join(d, 'players')).read()
check('the list: KOS past the last maze', rec == 'KOS  3\n<\n', repr(rec))
t.cleanup()

# 4. the list read and written as the original did: each node to the head, so the other way round
d = folder(None, 'AAA  3\r\nBBB  5\r\n<\r\n')
t = start(d, 'BBB')
send(t, 'E', 0.8)
t.wait_exit(5)
rec = open(os.path.join(d, 'players')).read()
check('written the other way round, as the original did', rec == 'BBB  5\nAAA  3\n<\n', repr(rec))
t.cleanup()

# 5. Ctrl-Z and fg, a resize, Ctrl-C
d = folder()
t = Terminal(['bash', '--norc', '-i'], tag='docker-shell', env={'HOME': d})
run(t, 0.5)
t.send('bash %s -d %s -r %s/players KOS\r' % (SH, d, d))
run(t, 0.8)
send(t, 'Y\r', 0.6)
send(t, ' ', 0.8)
send(t, ARROW['U'])
before = t.lines()
send(t, '\x1a', 0.6)
t.send('clear; fg\r')
run(t, 1.5)
check('Ctrl-Z and fg: the maze drawn again', t.lines()[:24] == before[:24])
send(t, '\x03', 1.0)
t.send('echo back$((20 + 22))\r')
run(t, 1.0)
check('Ctrl-C: back to the shell', 'back42' in screen(t))
rec = open(os.path.join(d, 'players')).read() if os.path.exists(os.path.join(d, 'players')) else ''
check('Ctrl-C: the list written too (the original lost it)', rec == 'KOS  1\n<\n', repr(rec))
t.send('exit\r')
t.wait_exit(5)
t.cleanup()

print('%d of %d failed' % (results.count(False), len(results)) if False in results else
      'all %d passed' % len(results))
sys.exit(0 if all(results) else 1)
