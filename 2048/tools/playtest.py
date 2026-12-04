#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - 2048.sh as a player meets it, in a pseudo-terminal: -h, a terminal too small, the board
after moves by every kind of key (the same as compare.py's model), colours, a new game asked and
cancelled, a win and keep going, a game over and try again, the best score kept, a resize, Ctrl-Z and fg,
Esc twice, Ctrl-C, the terminal left as it was.

usage: playtest.py      (needs pyte; the exit status is 0 when every check passes)
"""
import fcntl, os, re, signal, struct, subprocess, sys, tempfile, termios, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
sys.path.insert(0, HERE)
from human import Terminal
import compare

SH = os.environ.get('GAME2048_SH', os.path.join(HERE, '..', '2048.sh'))
HOME = tempfile.mkdtemp(prefix='2048-home-')
ENV = {'HOME': HOME, 'COLORTERM': ''}
ARROW = {'U': '\x1b[A', 'D': '\x1b[B', 'R': '\x1b[C', 'L': '\x1b[D'}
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


def send(t, s, secs=0.4):
    os.write(t.fd, s.encode())
    run(t, secs)


def check(name, ok, info=''):
    results.append(bool(ok))
    print('%s %-50s %s' % ('ok  ' if ok else 'FAIL', name, info))


def board(t, colour, rows=24, cols=80):
    """the 16 numbers on the screen, row by row (0 for an empty cell)"""
    bw = 38 if colour else 33
    top = (rows - 17 - 5) // 2 + 1
    y0, x0 = top + 2 - 1, (cols - bw) // 2           # zero-based
    gx = 2 if colour else 1
    lines = t.lines()
    out = []
    for r in range(4):
        for c in range(4):
            x = x0 + gx + c * (7 + gx)
            s = lines[y0 + 1 + r * 4 + 1][x:x + 7].strip()
            out.append(int(s) if s.isdigit() else 0)
    return out


def model_board(seed, commands, given=None):
    g = compare.Game(seed, given)
    for c in commands:
        g.command(c)
    return g.grid, g.score


def score(t):
    m = re.search(r'SCORE (\d+).*BEST (\d+)', screen(t))
    return (int(m.group(1)), int(m.group(2))) if m else None


# 1. -h, a wrong option, a terminal too small
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h prints the options', p.returncode == 0 and '-a' in p.stdout and '-s seed' in p.stdout)
p = subprocess.run(['bash', SH, '-c', '16'], capture_output=True, text=True)
check('-c 16 is refused', 'usage' in p.stdout)
for cols, rows in ((41, 24), (80, 21)):
    t = Terminal(['bash', SH], cols=cols, rows=rows, tag='2048-small', env=ENV)
    t.wait_exit(5)
    check('a %dx%d terminal is refused' % (cols, rows), 'at least 42x22' in screen(t) and t.exit_code() == 1)
    t.cleanup()

# 2. moves by every kind of key, in ASCII, against the model
t = Terminal(['bash', SH, '-a', '-s', '1234'], tag='2048-ascii', env=ENV)
check('the board, the score and the keys are drawn', wait_text(t, r'SCORE 0 +BEST 0') and
      wait_text(t, 'arrows/WASD/HJKL'))
seen = board(t, False)
want, _ = model_board(1234, '')
check('the first two tiles are the model\'s', seen == want, str(seen))
done = ''
keys = [('arrows', ''.join(ARROW[c] for c in 'LURD'), 'LURD'), ('WASD', 'awds', 'LURD'),
        ('HJKL', 'hkjl', 'LUDR'), ('8 4 6 2', '4862', 'LURD')]
for name, k, cmds in keys:
    for ch in re.findall(r'\x1b\[.|.', k):
        send(t, ch, 0.15)
    done += cmds
    run(t, 0.3)
    seen = board(t, False)
    want, sc = model_board(1234, done)
    check('%s move it as the model does' % name, seen == want and score(t)[0] == sc,
          '' if seen == want else '%s %s' % (seen, want))
check('the score so far', score(t) is not None and score(t)[0] == sc, str(score(t)))
check('empty cells are dots in ASCII', '|   .   |' in screen(t) or 0 not in seen)

# 3. a new game: asked when the score is not 0, n says no, y begins it
send(t, 'n')
check('n asks first', 'Start a new game?' in screen(t))
send(t, ARROW['R'])                                   # nothing while asked
outside = lambda b: b[:4] + b[12:]                    # the rows the question leaves to be seen
check('a move is not made while asked', outside(board(t, False)) == outside(seen))
send(t, 'n')
check('n again: no new game', 'Start a new game?' not in screen(t) and board(t, False) == seen)
send(t, 'n'); send(t, 'y')
check('y: a new game', score(t) is not None and score(t)[0] == 0 and sum(1 for v in board(t, False) if v) == 2)

# 4. q, the best score kept, the terminal as it was
send(t, 'q')
t.wait_exit(5)
check('q quits', not t.alive or t.exit_code() == 0)
check('the terminal is as it was', t.terminal_restored())
best = open(os.path.join(HOME, '.2048')).read().strip() if os.path.exists(os.path.join(HOME, '.2048')) else ''
check('the best score is kept in ~/.2048', best == str(sc), best)
t.cleanup()

# 5. colours, a win, keep going
win = [1024, 1024, 0, 0] + [0] * 12
t = Terminal(['bash', SH, '-c', '256', '-n', '-s', '7'], tag='2048-win',
             env=dict(ENV, GAME2048_BOARD=' '.join(map(str, win))))
wait_text(t, 'SCORE')
check('the best score is read again', score(t) == (0, int(best or 0)), str(score(t)))
check('a given board is drawn in colour', board(t, True) == win)
sc_ = t.screen.buffer
y_mid, x_tile, x_empty = 5, 23 + 2, 23 + 9 * 2 + 2
check('a tile and an empty cell differ in colour', sc_[y_mid - 1][x_tile].bg != sc_[y_mid - 1][x_empty].bg,
      '%s %s' % (sc_[y_mid - 1][x_tile].bg, sc_[y_mid - 1][x_empty].bg))
send(t, ARROW['L'])
check('1024 + 1024: You win!', 'You win!' in screen(t))
want, _ = model_board(7, 'L', win)
check('the board under the box is the model\'s', board(t, True)[:4] == want[:4])
send(t, ARROW['R'])
check('no move while the box is up', 'You win!' in screen(t))
send(t, ' ')
check('space: keep going', 'You win!' not in screen(t) and board(t, True) == want)
send(t, ARROW['R'])
want, _ = model_board(7, 'LKR', win)
check('it plays on', board(t, True) == want, '%s %s' % (board(t, True), want))
send(t, '\x1b', 0.2); send(t, '\x1b')
t.wait_exit(5)
check('Esc twice quits', t.exit_code() == 0 and t.terminal_restored())
t.cleanup()

# 6. game over, try again; 24-bit colours
end = [2, 4, 2, 4, 4, 2, 4, 2, 2, 4, 2, 4, 4, 2, 0, 8]
t = Terminal(['bash', SH, '-c', '24', '-s', '3'], tag='2048-over',
             env=dict(ENV, GAME2048_BOARD=' '.join(map(str, end))))
wait_text(t, 'SCORE')
bg = t.screen.buffer[4][23 + 2].bg
check('24-bit colours: the original\'s 2', bg.lower() == 'eee4da', bg)
send(t, ARROW['L'], 0.8)
g = compare.Game(3, end); g.command('L')
check('the last move fills the board: Game over!', g.over and 'Game over!' in screen(t))
send(t, '\r')
check('Enter: a new game', 'Game over!' not in screen(t) and score(t)[0] == 0 and
      sum(1 for v in board(t, True) if v) == 2)
t.send('\x03')
t.wait_exit(5)
check('Ctrl-C quits, the terminal as it was', t.exit_code() is not None and t.terminal_restored())
t.cleanup()

# 7. a resize: the board in the middle of the new size; too small, then big again
t = Terminal(['bash', SH, '-a', '-s', '9'], tag='2048-resize', env=ENV)
wait_text(t, 'SCORE')
first = board(t, False)


def resize(rows, cols):
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', rows, cols, 0, 0))
    t.screen.resize(rows, cols)
    os.killpg(os.getpgid(t.pid), signal.SIGWINCH)
    run(t, 1)


resize(30, 100)
check('a bigger terminal: the board in its middle', board(t, False, 30, 100) == first)
resize(20, 100)
check('too small: it says so', 'at least 42x22' in screen(t))
send(t, ARROW['L'])
resize(24, 80)
check('big enough again: the same board', board(t, False) == first)
t.send('q')
t.wait_exit(5)
t.cleanup()

# 8. Ctrl-Z and fg in a shell: the screen comes back
t = Terminal(['bash', '--norc', '-i'], tag='2048-shell', env=ENV)
run(t, 0.5)
t.send('bash %s -a -s 11\r' % SH)
wait_text(t, 'SCORE')
send(t, ARROW['L'])
before = t.lines()
send(t, '\x1a')
stopped = wait_text(t, 'Stopped|stopped', 5)
t.send('clear; fg\r')
run(t, 1.5)
check('Ctrl-Z stops it', stopped)
check('fg draws the board again', t.lines()[1:23] == before[1:23])
send(t, ARROW['R'])
want, _ = model_board(11, 'LR')
check('it plays on after fg', board(t, False) == want)
send(t, 'q')
t.send('echo back$((20 + 22))\r')
check('q after fg: back to the shell', wait_text(t, 'back42', 5))
t.send('exit\r')
t.wait_exit(5)
t.cleanup()

print('%d of %d failed' % (results.count(False), len(results)) if False in results else
      'all %d passed' % len(results))
sys.exit(0 if all(results) else 1)
