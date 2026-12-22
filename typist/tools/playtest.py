#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - typist.sh as a pupil meets it in a terminal, the things compare.py does not do: -h, no terminal,
a terminal too small; a lesson from a shell and back, the terminal as it was; Ctrl-Z and fg at a question, in a
drill and on a speed page (the screen drawn again, reverse video and all, and the lesson going on); a resize (drawn
again at the next key: bash runs the WINCH trap when its read returns); Ctrl-C in a lesson.

usage: playtest.py      (needs pyte)
"""
import fcntl, os, struct, subprocess, sys, tempfile, termios, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('TYPIST_SH', os.path.join(HERE, '..', 'typist.sh'))
results = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.02)


def screen(t):
    return '\n'.join(l.rstrip() for l in t.lines())


def send(t, s, secs=0.5):
    t.send(s)
    run(t, secs)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-60s %s' % ('ok  ' if ok else 'FAIL', name, info))


def picture(t, rows=24, cols=80):
    """The characters and the reverse video of the top left 24x80."""
    return [(''.join(t.screen.buffer[y][x].data for x in range(cols)),
             ''.join('1' if t.screen.buffer[y][x].reverse else '0' for x in range(cols))) for y in range(rows)]


def shell(tag, d):
    t = Terminal(['bash', '--norc', '-i'], tag=tag, env={'HOME': d})
    run(t, 0.5)
    t.send('stty -a > %s/before; bash %s; stty -a > %s/after\r' % (d, SH, d))
    run(t, 1.0)
    return t


def same_stty(d):
    return open(d + '/before').read() == open(d + '/after').read()


# 1. -h, no terminal, a small terminal
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h: the lessons and the keys', p.returncode == 0 and 't1-t16 touch typing' in p.stdout and 'Ctrl-Z' in p.stdout)
p = subprocess.run(['bash', SH], capture_output=True, text=True, stdin=subprocess.DEVNULL)
check('no terminal: said so', p.returncode == 1 and 'needs a terminal' in p.stdout)
t = Terminal(['bash', SH], tag='typist-small', cols=79, rows=24)
t.wait_exit(5)
check('a 79x24 terminal is refused', 'at least 80x24' in screen(t))
t.cleanup()

# 2. a lesson from a shell: T13, its one page, the end, the shell back as it was
d = tempfile.mkdtemp()
t = shell('typist-t13', d)
check('the first question', 'enter teminal type [ HP(1) , DEC(2) , Heath(3) ] ?' in screen(t))
send(t, '2\r')
check('the lessons and the second question', 'touch typing (t1 - t16)' in screen(t) and
      'enter the desired lesson name ?' in screen(t))
send(t, 't13\r', 0.8)
check('T13: "There is no Lesson 13!"', 'There is no Lesson 13!' in screen(t) and 'hit any key to continue' in screen(t))
send(t, 'x', 1.0)
t.send('echo back$((20 + 22))\r')
run(t, 1.0)
lines = screen(t).split('\n')
check('the end: the screen cleared, the shell back on its first line', lines[0].endswith('echo back$((20 + 22))') and
      lines[1] == 'back42' and 'Lesson 13' not in screen(t))
check('the terminal as it was', same_stty(d))
t.send('exit\r')
t.wait_exit(5)
t.cleanup()

# 3. Ctrl-Z and fg: at a question, in a drill, on a speed page; a resize; Ctrl-C
d = tempfile.mkdtemp()
t = shell('typist-suspend', d)
send(t, '2')
send(t, '\x1a', 0.6)
t.send('clear; fg\r')
run(t, 1.2)
check('Ctrl-Z at a question: it is asked again with the answer so far',
      'enter teminal type [ HP(1) , DEC(2) , Heath(3) ] ? 2' in screen(t))
send(t, '\r')
send(t, 't1\r', 0.8)
for _ in range(3):
    send(t, ' ', 0.6)  # the three pages of text
check('T1: the first drill line', 'Hit the F-key four times' in screen(t) and 'ffff' in screen(t))
send(t, 'fxf', 0.5)
before = picture(t)
check('a wrong key: an X under it', before[10][0][:3] == ' X ', repr(before[10][0][:5]))
send(t, '\x1a', 0.6)
t.send('clear; fg\r')
run(t, 1.2)
check('Ctrl-Z and fg in a drill: the screen drawn again', picture(t) == before)
send(t, 'x\r', 0.6)
check('the drill goes on: the next line', 'fff fff fff ff ff ff f f f' in screen(t))
fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', 30, 100, 0, 0))
before = picture(t)
t.screen.resize(30, 100)
t.screen.erase_in_display(2)  # (a terminal may lose its picture on a resize: only a redraw brings it back)
send(t, 'f', 1.0)  # (bash runs the WINCH trap when its read returns: at the next key, before the key is taken)
check('a resize: the screen drawn again at the next key, the key taken', picture(t) == before and
      (t.screen.cursor.y, t.screen.cursor.x) == (10, 1))
send(t, '\x03', 1.0)
t.send('echo back$((20 + 22))\r')
run(t, 1.0)
check('Ctrl-C in a drill: back to the shell', 'back42' in screen(t))
check('Ctrl-C: the terminal as it was', same_stty(d))
t.send('exit\r')
t.wait_exit(5)
t.cleanup()

d = tempfile.mkdtemp()
t = shell('typist-speed', d)
send(t, '2\r')
send(t, 's2\r', 0.8)
send(t, ' ', 0.6)
check('S2: a speed line', 'A man can live well even in a palace.' in screen(t))
send(t, 'A mxn', 0.6)
before = picture(t)
check('a wrong key: the right one in reverse video', before[6][1][:5] == '00010' and before[6][0][:5] == 'A man')
send(t, '\x1a', 0.6)
t.send('clear; fg\r')
run(t, 1.2)
check('Ctrl-Z and fg on a speed page: drawn again, reverse video and all', picture(t) == before)
send(t, ' can live well even in a palace.\r', 1.0)
check('the figures after the page', 'typing speed (words per minute) = ' in screen(t) and 'percent errors' in screen(t))
send(t, '\x03', 1.0)
check('Ctrl-C: the terminal as it was', same_stty(d))
t.send('exit\r')
t.wait_exit(5)
t.cleanup()

print('%d of %d failed' % (results.count(False), len(results)) if False in results else
      'all %d passed' % len(results))
sys.exit(0 if all(results) else 1)
