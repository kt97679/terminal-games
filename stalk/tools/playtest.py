#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""stalk.sh as a player meets it: start, quit, Ctrl-C, Ctrl-Z and fg at three
places, a small terminal, Enter, a Russian layout, cursor keys, death, the
way home into the next dungeon, the boss key; and in English (-e): the title,
the help, junk shown and dropped as ASCII, death with its ordinal, quitting."""
import os, re, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from human import Terminal

STALK = os.environ.get('STALK_SH', os.path.join(HERE, '..', 'stalk.sh'))   # the game beside this folder
results = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.02)


def screen(t):
    return '\n'.join(l.rstrip() for l in t.lines())


def wait_text(t, text, secs=10):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.02)
        if re.search(text, screen(t)):
            return True
    return False


def send_utf8(t, s):
    os.write(t.fd, s.encode())


def check(name, ok, info=''):
    results.append(ok)
    print('%s %-44s %s' % ('ok  ' if ok else 'FAIL', name, info))


def start(env=None, number='42', shell=False, opts=()):
    if shell:
        t = Terminal(['bash', '--norc', '-i'], tag='stalkplay', env=env)
        run(t, 0.5)
        t.send('stty -a > /tmp/stalk-stty-before; %s; stty -a > /tmp/stalk-stty-after\r' % STALK)
    else:
        t = Terminal(['bash', STALK] + list(opts), tag='stalkplay', env=env)
    english = '-e' in opts
    wait_text(t, 'THINK OF A NUMBER' if english else 'ЗАГАДАЙТЕ')
    t.send('x')
    run(t, 0.1)
    t.send(number + '\r')
    wait_text(t, 'BACKPACK' if english else 'РЮКЗАК')
    run(t, 0.3)
    return t


def finish(t):
    t.send('X')
    run(t, 0.2)
    t.send('D')
    t.wait_exit(5)


# 1. quit with X, D
t = start()
t.send('X')
ok1 = wait_text(t, 'ЗАКОНЧИТЬ ИЗВОЛИТЕ')
t.send('n')
run(t, 0.3)
alive = t.alive
t.send('X')
run(t, 0.2)
t.send('d')
ok2 = wait_text(t, 'ВАШ СЧЕТ')
t.wait_exit(5)
check('X asks, N goes on, D ends with the score', ok1 and alive and ok2 and not t.alive, 'exit %s' % t.exit_code())
check('terminal restored after X', t.terminal_restored(), str(t.errors()[:1]))
t.cleanup()

# 2. Ctrl-C
t = start()
t.send('\x03')
t.wait_exit(5)
check('Ctrl-C ends the game', not t.alive)
check('terminal restored after Ctrl-C', t.terminal_restored(), str(t.errors()[:1]))
t.cleanup()

# 3. Ctrl-Z and fg: in the game, while typing the number, in the help
for where in ('game', 'number', 'help'):
    t = Terminal(['bash', '--norc', '-i'], tag='stalkz')
    run(t, 0.5)
    t.send('stty -g > /tmp/stalk-g1; %s; stty -g > /tmp/stalk-g2\r' % STALK)
    wait_text(t, 'ЗАГАДАЙТЕ')
    t.send('x')
    run(t, 0.2)
    if where == 'number':
        t.send('4')
        run(t, 0.2)
        t.send('\x1a')
        run(t, 0.5)
        stopped = 'Stopped' in screen(t) or 'stopped' in screen(t)
        t.send('fg\r')
        run(t, 0.8)
        t.send('2\r')
    else:
        t.send('42\r')
    wait_text(t, 'РЮКЗАК')
    run(t, 0.3)
    if where == 'help':
        t.send('H')
        wait_text(t, 'ДАЛЬШЕ')
    if where != 'number':
        t.send('\x1a')
        run(t, 0.5)
        stopped = 'Stopped' in screen(t) or 'stopped' in screen(t)
        t.send('fg\r')
        run(t, 0.8)
    s = screen(t)
    if where == 'help':
        back = 'ДАЛЬШЕ' in s
        t.send(' ')
        run(t, 0.3)
        t.send(' ')
        back = back and wait_text(t, 'РЮКЗАК')
    elif where == 'game':
        back = 'ПОДЗЕМЕЛЬЕ' in s and 'РЮКЗАК' in s and '@' in s
        t.send('6')
        run(t, 0.3)
        back = back and 'ЭНЕРГИЯ' in screen(t)
    else:
        back = 'ПОДЗЕМЕЛЬЕ' in s and 'РЮКЗАК' in s
    t.send('X')
    run(t, 0.2)
    t.send('D')
    wait_text(t, 'ВАШ СЧЕТ')
    run(t, 0.5)
    restored = open('/tmp/stalk-g1').read() == open('/tmp/stalk-g2').read() if os.path.exists('/tmp/stalk-g2') else False
    check('Ctrl-Z and fg %s' % where, stopped and back and restored, 'stopped %s, back %s, terminal %s' % (stopped, back, restored))
    t.send('exit\r')
    t.wait_exit(5)
    t.cleanup()
    for f in ('/tmp/stalk-g1', '/tmp/stalk-g2'):
        os.path.exists(f) and os.unlink(f)

# 4. a small terminal
t = Terminal(['bash', STALK], cols=60, rows=20, tag='stalksmall')
t.wait_exit(5)
check('a 60x20 terminal is refused', 'at least 80x24' in screen(t) and t.exit_code() == 1, repr(screen(t).strip()[:60]))
t.cleanup()

# 5. Enter at the help pages, a Russian layout, cursor keys
t = start()
send_utf8(t, 'р')                      # the H key with a Russian layout
ok = wait_text(t, 'ДАЛЬШЕ', 3)
t.send('\r')
ok2 = wait_text(t, 'ПОЙДЕМ ДАЛЬШЕ', 3)
t.send('\r')
ok3 = wait_text(t, 'РЮКЗАК', 3) and 'ПОЙДЕМ' not in screen(t)
check('р (H on a Russian layout) shows the help', ok)
check('Enter turns the help pages, once each', ok2 and ok3)
before = [l for l in t.lines()]
t.send('\x1b[C')                       # cursor right: the same as 6
run(t, 0.5)
moved = before != [l for l in t.lines()] and 'ЧТО-ЧТО' not in screen(t)
check('a cursor key moves (or bumps a wall)', moved)
finish(t)
t.cleanup()

# 6. death
t = start(env={'STALK_PATCH': 'ENERGY=-5'})
t.send('0')
ok = wait_text(t, 'ЖЕРТВОЙ ЭТОГО ПОДЗЕМЕЛЬЯ') and wait_text(t, 'ВАШ СЧЕТ')
t.wait_exit(5)
check('death, the score, the end', ok and not t.alive)
check('terminal restored after death', t.terminal_restored())
t.cleanup()

# 7. home with the ball: the next dungeon
t = start(env={'STALK_PATCH': 'BALL=1 ROW=2 COL=3'})
t.send('4')
ok = wait_text(t, 'А ДАЛЬШЕ ПОЙДЕТЕ')
t.send('Y')
ok2 = wait_text(t, 'ПОДЗЕМЕЛЬЕ +2', 10) and wait_text(t, 'РЕЙТИНГ +50', 3)
check('home with the ball, Y: dungeon 2, rating 50', ok and ok2)
finish(t)
t.cleanup()

# 8. the boss key
t = start()
t.send('N')
run(t, 0.5)
hidden = 'РЮКЗАК' not in screen(t)
t.send('Q')
run(t, 0.3)
still = 'РЮКЗАК' not in screen(t)
t.send('p')
back = wait_text(t, 'РЮКЗАК', 3)
check('N hides the screen until P', hidden and still and back)
finish(t)
t.cleanup()

# 9. in English
CYR = re.compile('[\u0400-\u04ff]')
t = Terminal(['bash', STALK, '-e'], tag='stalkplay')
title = wait_text(t, 'THINK OF A NUMBER') and 'S T A L K' in screen(t) and not CYR.search(screen(t))
t.send('x')
run(t, 0.1)
t.send('42\r')
panel = wait_text(t, 'BACKPACK:') and all(w in screen(t) for w in ('RATING', 'ENERGY', 'DEFENCE', 'IN BANK', 'HAZARD'))
run(t, 0.3)
check('-e: the title and the panel in English', title and panel and not CYR.search(screen(t)), repr(screen(t)[:40]))
t.send('H')
page1 = wait_text(t, 'ALL RIGHT, I WILL GIVE YOU A HINT') and not CYR.search(screen(t))
t.send(' ')
page2 = wait_text(t, 'WELL THEN, SHALL WE GO ON') and not CYR.search(screen(t))
t.send(' ')
back = wait_text(t, 'BACKPACK:')
check('-e: the help in English, both pages', page1 and page2 and back)
t.send('X')
asked = wait_text(t, 'WOULD YOU CARE TO FINISH')
t.send('y')
score = wait_text(t, 'YOUR SCORE')
t.wait_exit(5)
check('-e: X asks in English, Y ends with the score', asked and score and not t.alive)
t.cleanup()

t = start(env={'STALK_PATCH': 'BP1=122 BP2=96 BP3=126'}, opts=['-e'])
row = t.lines()[10]
shown = row[66:].split() == ['z', '`', '~', '.', '.', '.']
t.send('D')
run(t, 0.2)
t.send('z')
run(t, 0.5)
dropped = t.lines()[10][66:].split()[0] != 'z' and not CYR.search(screen(t))
check('-e: junk shown as ASCII, dropped by its letter', shown and dropped, repr(row[64:].rstrip()))
finish(t)
t.cleanup()

t = start(env={'STALK_PATCH': 'ENERGY=-5'}, opts=['-e'])
t.send('0')
ok = wait_text(t, 'VICTIM OF THIS DUNGEON') and wait_text(t, 'YOUR SCORE')
m = re.search(r'BECOME THE +(\d+)(ST|ND|RD|TH) VICTIM', screen(t))
right = bool(m) and m.group(2) == ('TH' if int(m.group(1)) % 100 // 10 == 1 else
                                   {1: 'ST', 2: 'ND', 3: 'RD'}.get(int(m.group(1)) % 10, 'TH'))
t.wait_exit(5)
check('-e: death, the victim\'s ordinal, the score', ok and right and not t.alive, m.group(0) if m else '')
t.cleanup()

# the number, read as the original's Pascal runtime read it: the dungeon it gives, against the plain number's
def first_state(lines, opts=()):
    dump = '/tmp/stalk-playtest-dump'
    if os.path.exists(dump):
        os.remove(dump)
    t = Terminal(['bash', STALK] + list(opts), tag='stalkplay', env={'STALK_COUNT': '7', 'STALK_DUMP': dump})
    wait_text(t, 'THINK OF A NUMBER' if '-e' in opts else 'ЗАГАДАЙТЕ')
    t.send('x')
    run(t, 0.1)
    for line in lines:
        send_utf8(t, line + '\r')
        run(t, 0.2)
    wait_text(t, 'BACKPACK' if '-e' in opts else 'РЮКЗАК')
    run(t, 0.3)
    raw = bytes(t.raw)
    finish(t)
    t.cleanup()
    return (open(dump).readline() if os.path.exists(dump) else None), raw


zero, raw0 = first_state(['0'])
bad, raw = first_state(['abc'])
check('a line with no number: Bad integer, the dungeon of 0', bad == zero and 'BАД ИНТЕГЕР'.encode() in raw and
      'BАД ИНТЕГЕР'.encode() not in raw0)
lone, raw = first_state(['-', '5'])
minus5, _ = first_state(['-5'])
check('a lone sign reads on: -, Enter, 5 is -5', lone == minus5 and lone != zero)
over, raw = first_state(['70000'])
wrapped, raw2 = first_state(['4464'])
check('70000: 4464, and its overflow check says Bad integer', over == wrapped and 'BАД ИНТЕГЕР'.encode() in raw and
      'BАД ИНТЕГЕР'.encode() not in raw2)
bad, raw = first_state(['abc'], ('-e',))
check('-e: Bad integer as the runtime wrote it', b'Bad integer' in raw)

print('%d of %d passed' % (sum(results), len(results)))
sys.exit(0 if all(results) else 1)
