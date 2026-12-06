#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - spcinv.sh as a player meets it, in a pseudo-terminal: -h and wrong options, a terminal too small,
the level asked (again after a wrong answer, small letters taken), the instructions, the screen of a game, the base
moved by , . and the arrows, a missile fired, an invader shot (the score), Esc and the question, Return - a new game,
Esc - the end, the highest score kept and shown, Ctrl-Z and fg, Ctrl-C, the terminal as it was; at 4800 baud with -o
the original's way (the screen at the line's pace, the cursor seen, the game held up), and by default smoothed (each
tick at once, the cursor hidden, the base going evenly at about the same speed, a missile ! in its gap when ready).

usage: playtest.py      (needs pyte)
"""
import os, re, subprocess, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('SPCINV_SH', os.path.join(HERE, '..', 'spcinv.sh'))
HOME = tempfile.mkdtemp(prefix='spcinv-home-')
ENV = {'HOME': HOME}
results = []


def run(t, secs):
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.02)


def screen(t):
    return '\n'.join(l.rstrip() for l in t.lines())


def send(t, s, secs=0.3):
    os.write(t.fd, s.encode())
    run(t, secs)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-52s %s' % ('ok  ' if ok else 'FAIL', name, info))


def base(t):
    """the base's column, from the bottom line (-- --, or --!-- smoothed with a missile ready)"""
    m = re.search(r'--[ !]--', t.lines()[23])
    return m.start() if m else -1


def gap(t):
    """what is in the gap of the base"""
    b = base(t)
    return t.lines()[23][b + 2] if b >= 0 else None


def score(t):
    m = re.search(r'Bases:\s+(\d+)\s+Score:\s+(\d+)\s+Highest:\s+(\d+)', t.lines()[1])
    return tuple(int(g) for g in m.groups()) if m else None


# 1. -h, wrong options, a small terminal
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h prints the options and keys', p.returncode == 0 and '-b baud' in p.stdout and 'Esc' in p.stdout)
for bad in (['-b', 'x'], ['-t', '55'], ['-z']):
    p = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
    check('%s is refused' % ' '.join(bad), 'usage' in p.stdout)
t = Terminal(['bash', SH], tag='spc-small', cols=80, rows=23, env=ENV)
t.wait_exit(5)
check('an 80x23 terminal is refused', 'at least 80x24' in screen(t))
t.cleanup()

# 2. the level, the instructions, a game (the line as fast as it goes)
t = Terminal(['bash', SH, '-b', '0'], tag='spc', env=ENV)
run(t, 0.8)
check('the level asked', 'Beginner, Intermediate, or Expert? (B/I/E):' in screen(t))
send(t, 'x\r', 0.5)
check('a wrong answer: asked again', screen(t).count('Beginner, Intermediate, or Expert?') == 2)
send(t, 'b\r', 0.5)
check('b (as the N2 keyboard\'s B): the instructions', 'Insert quarter in nearest programmer' in screen(t))
send(t, '\r', 0.0)
end = time.time() + 2          # (not longer: a bomb may hit a barrier soon)
while time.time() < end and not (score(t) and t.lines()[22].count('#####') == 6):
    t.pump(0.005)
run(t, 0.05)
check('Return: the game\'s screen', score(t) == (3, 0, 0) and 'SPACE INVADERS!' in t.lines()[1], str(score(t)))
check('six rows of eight invaders', sum(l.count('-O-') for l in t.lines()) == 48)
check('the barriers', t.lines()[21].count('#####') == 6 and t.lines()[22].count('#####') == 6)
b0 = base(t)
send(t, '.', 0.4)
b1 = base(t)
check('. moves the base right, on and on', b1 > b0 + 3, '%d %d' % (b0, b1))
send(t, ' ', 0.1)
b2 = base(t)
run(t, 0.3)
check('Space stops it', base(t) == b2, '%d %d' % (b2, base(t)))
send(t, '\x1b[D', 0.15)
send(t, '\x1b[B', 0.1)
check('the left arrow moves it left, the down arrow stops it', base(t) < b2, '%d %d' % (b2, base(t)))
# under the first column (missile x = base + 2 in [11, 15], 1-based): the base's '-' at 0-based base(t)
while base(t) + 1 < 10:
    send(t, '.', 0.03)
    send(t, 'x', 0.02)
while base(t) + 1 > 12:
    send(t, ',', 0.03)
    send(t, 'x', 0.02)
send(t, ' ', 0.05)
check('Space fires: a missile', '!' in screen(t))
end = time.time() + 6
while time.time() < end and (score(t) or (0, 0))[1] == 0:
    run(t, 0.2)
    send(t, ' ', 0.05)
check('an invader shot: the score', (score(t) or (0, 0))[1] > 0, str(score(t)))
got = score(t)[1] if score(t) else 0
send(t, '\x1b', 0.6)
check('Esc: the question', 'Press RETURN to play again, ESC to quit:' in t.lines()[23])
check('the cursor seen at the question, after it', not t.screen.cursor.hidden and
      t.screen.cursor.x == len('Press RETURN to play again, ESC to quit:') + 1, str(t.screen.cursor.x))
send(t, '\r', 1.0)
check('Return: a new game, the highest score kept', score(t) == (3, 0, got), str(score(t)))
check('the cursor hidden again', t.screen.cursor.hidden)
send(t, '\x1b', 0.5)
send(t, '\x1b', 0.8)
t.wait_exit(5)
check('Esc, Esc: the end, the screen cleared', t.exit_code() == 0 and screen(t).strip() == '')
check('the terminal is as it was', t.terminal_restored())
high = open(os.path.join(HOME, '.spcinv')).read().strip() if os.path.exists(os.path.join(HOME, '.spcinv')) else ''
check('the highest score kept in ~/.spcinv', high == str(got), high)
t.cleanup()

# 3. the line of 4800 baud: with -o the original's way - the first screen takes its time, as on the DVK, and the
# game waits for the line; by default each tick is drawn at once and the base goes evenly, as fast on the average
p = subprocess.run(['bash', SH], input=b'C 0\nk 69\nk 13\nk 10\ne 3\n', capture_output=True,
                   env=dict(os.environ, SPCINV_TEST='1'))
first = len(p.stdout.split(b'\x1f\x1f', 1)[1].split(b'\x1f')[0])   # the game's first screen, in characters


def watch(t, secs, every=None):
    """pumps the terminal often for secs; every(t) after each pump"""
    end = time.time() + secs
    while time.time() < end:
        t.pump(0.003)
        if every:
            every(t)


speed = {}
for opts in (['-o'], []):
    o = ' '.join(opts) or 'smoothed'
    t = Terminal(['bash', SH] + opts, tag='spc-4800', env=ENV)
    run(t, 0.5)
    send(t, 'E\r', 0.0)
    t0 = time.time()
    while time.time() < t0 + 10 and sum(l.count('-O-') for l in t.lines()) < 48:
        watch(t, 0.01)
    took, want = time.time() - t0, (first - 64) * 10 / 4800 if opts else 0
    check('4800 baud, %s: the first screen in %.1f s (%d characters)' % (o, want, first),
          abs(took - want) < 0.25 * want + 0.2, '%.2f s' % took)
    n0 = len(t.chunks)
    watch(t, 2.0)                    # the invaders marching: the line busy all the time
    ch = t.chunks[n0:]
    sizes = sorted(len(c[1]) for c in ch)
    gaps = sorted(b[0] - a[0] for a, b in zip(ch, ch[1:]))
    if opts:
        check('4800 baud, -o: the screen changes a few characters at a time', len(ch) > 100 and
              sizes[len(sizes) // 2] <= 12 and gaps[len(gaps) * 99 // 100] < 0.03,
              '%d pieces, half up to %d bytes, 99%% of the pauses up to %.0f ms' %
              (len(ch), sizes[len(sizes) // 2], 1000 * gaps[len(gaps) * 99 // 100]))
        check('4800 baud, -o: the cursor seen, as on the VT52', b'\x1b[?25l' not in t.raw and not t.screen.cursor.hidden)
        check('4800 baud, -o: the gap of the base empty (the cursor stands there)', gap(t) == ' ')
    else:
        check('4800 baud, smoothed: the cursor hidden', t.screen.cursor.hidden)
        check('4800 baud, smoothed: no missile ready in the hangar', gap(t) == ' ', repr(gap(t)))
    for attempt in range(3):         # (again if a bomb hit the base on its way)
        steps = []
        os.write(t.fd, b'.')
        end = time.time() + 6
        while time.time() < end and base(t) < 30:
            watch(t, 0.005, lambda t: (not steps or steps[-1][1] != base(t)) and base(t) >= 0 and
                  steps.append((time.time(), base(t))))
        os.write(t.fd, b' ')         # while the line is busy
        watch(t, 0.7)
        b1 = base(t)
        watch(t, 0.7)
        if b1 >= 30 and base(t) == b1 and all(b[1] > a[1] for a, b in zip(steps, steps[1:])):
            break
    speed[o] = (steps[-1][1] - steps[0][1]) / (steps[-1][0] - steps[0][0])
    if not opts:
        g = sorted(b[0] - a[0] for a, b in zip(steps[3:], steps[4:]))   # (from the third step on)
        check('4800 baud, smoothed: the base goes evenly', g[-1] < 1.5 * g[len(g) // 2] and g[-1] < 0.12,
              'steps %.0f-%.0f ms, half up to %.0f' % (1000 * g[0], 1000 * g[-1], 1000 * g[len(g) // 2]))
        check('4800 baud, smoothed: the base as fast as with -o', 0.75 < speed[o] / speed['-o'] < 1.33,
              '%.1f and %.1f columns a second' % (speed[o], speed['-o']))
    check('4800 baud, %s: . moves the base, Space stops it' % o, b1 >= 30 and base(t) == b1, '%d %d' % (b1, base(t)))
    if not opts:
        check('4800 baud, smoothed: out of the hangar, a missile ready in the gap', gap(t) == '!', repr(gap(t)))
    gun, seen = b1 + 2, []
    above = ''.join(t.lines()[r][gun] for r in (21, 22))
    for i in range(3):
        os.write(t.fd, b' ')
        watch(t, 1.0, lambda t: seen.append('!' in screen(t)))
    hit = ''.join(t.lines()[r][gun] for r in (21, 22))
    check('4800 baud, %s: Space fires (a missile, or the barrier above hit)' % o,
          any(seen) or (hit != above and '#' in above), '%r -> %r' % (above, hit))
    t.send('\x03')
    t.wait_exit(5)
    if not opts:
        check('4800 baud, smoothed: the cursor seen again at the end', not t.screen.cursor.hidden and
              t.terminal_restored())
    t.cleanup()

# 4. the highest score read again; Ctrl-Z and fg; Ctrl-C
t = Terminal(['bash', '--norc', '-i'], tag='spc-shell', env=ENV)
run(t, 0.5)
t.send('bash %s -b 0\r' % SH)
run(t, 0.8)
send(t, 'E\r', 1.0)
check('the highest score read again', score(t) == (3, 0, got), str(score(t)))
before = t.lines()
send(t, '\x1a', 0.6)
check('Ctrl-Z: the cursor seen at the shell', not t.screen.cursor.hidden)
t.send('clear; fg\r')
run(t, 0.3)
again = t.lines()
check('Ctrl-Z and fg: the screen drawn again', again[1] == before[1] and sum(l.count('-O-') for l in again) == 48
      and again[21].count('#') > 20 and base(t) >= 0)
check('Ctrl-Z and fg: the cursor hidden again', t.screen.cursor.hidden)
send(t, '\x03', 1.0)
t.send('echo back$((20 + 22))\r')
run(t, 1.0)
check('Ctrl-C: back to the shell', 'back42' in screen(t))
t.send('exit\r')
t.wait_exit(5)
t.cleanup()

print('%d of %d failed' % (results.count(False), len(results)) if False in results else
      'all %d passed' % len(results))
sys.exit(0 if all(results) else 1)
