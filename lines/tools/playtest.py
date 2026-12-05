#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""playtest.py - lines.sh as a player meets it, in a pseudo-terminal: -h, wrong options, a terminal too small, the
opening and a move against compare.py's model, the cursor by every kind of key, a refused move and the bell, a
line and its points, the king's and the pretender's bars, the next balls hidden, help, the mouse, the end of a game
and the top ten kept, a new game, a resize, Ctrl-Z and fg, Esc twice, Ctrl-C, the terminal left as it was.

usage: playtest.py      (needs pyte; the exit status is 0 when every check passes)
"""
import fcntl, os, re, signal, struct, subprocess, sys, tempfile, termios, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
sys.path.insert(0, HERE)
from human import Terminal
import compare

SH = os.environ.get('LINES_SH', os.path.join(HERE, '..', 'lines.sh'))
HOME = tempfile.mkdtemp(prefix='lines-home-')
ENV = {'HOME': HOME}
ARROW = {'U': '\x1b[A', 'D': '\x1b[B', 'R': '\x1b[C', 'L': '\x1b[D'}
LETTERS = ' RGYBCMO'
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
    print('%s %-52s %s' % ('ok  ' if ok else 'FAIL', name, info))


def origin(rows=24, cols=80):
    """the first cell's top left corner, zero-based"""
    y0, x0 = max(1, (rows - 23) // 2 + 1), max(1, (cols - 70) // 2 + 1)
    return y0 + 3 - 1, x0 + 17 - 1


def board(t, rows=24, cols=80):
    """the colours on the screen (ASCII: a ball is its colour's letter), row by row"""
    by, bx = origin(rows, cols)
    lines = t.lines()
    out = []
    for y in range(9):
        for x in range(9):
            ch = lines[by + 2 * y][bx + 4 * x + 1].upper()
            out.append(LETTERS.index(ch) if ch.strip() and ch in LETTERS.upper() else 0)
    return out


def cursor(t):
    by, bx = origin()
    lines = t.lines()
    for y in range(9):
        for x in range(9):
            if lines[by + 2 * y][bx + 4 * x] == '[':
                return x, y
    return None


def flat(g):
    return [c for row in g.board for c in row]


def go(t, frm, to):
    """the cursor from FRM to TO by the arrows"""
    (x, y), (tx, ty) = frm, to
    keys = (ARROW['R'] if tx > x else ARROW['L']) * abs(tx - x) + (ARROW['D'] if ty > y else ARROW['U']) * abs(ty - y)
    for k in re.findall(r'\x1b\[.', keys):
        send(t, k, 0.05)
    run(t, 0.2)


def score(t):
    """the score in the right panel"""
    return t.lines()[4][61:].strip()


# 1. -h, wrong options, a terminal too small
p = subprocess.run(['bash', SH, '-h'], capture_output=True, text=True)
check('-h prints the options and keys', p.returncode == 0 and '-s seed' in p.stdout and 'Esc twice' in p.stdout)
for bad in (['-x'], ['-s', '4294967296'], ['-s', 'abc']):
    p = subprocess.run(['bash', SH] + bad, capture_output=True, text=True)
    check('%s is refused' % ' '.join(bad), 'usage' in p.stdout)
for cols, rows in ((69, 23), (80, 22)):
    t = Terminal(['bash', SH], cols=cols, rows=rows, tag='lines-small', env=ENV)
    t.wait_exit(5)
    check('a %dx%d terminal is refused' % (cols, rows), 'at least 70x23' in screen(t) and t.exit_code() == 1)
    t.cleanup()

# 2. the opening, the cursor, a move - ASCII, against the model
t = Terminal(['bash', SH, '-a', '-n', '-s', '2024'], tag='lines-ascii', env=ENV)
check('the board, the panels and the keys are drawn', wait_text(t, 'KING') and wait_text(t, r'q quit'))
g = compare.Game(2024)
check('the opening is the model\'s (seed 2024)', board(t) == flat(g), str(board(t)))
check('the next three are shown', re.search(r'NEXT +' + ' +'.join(LETTERS[c] * 2 for c in g.next), screen(t)) is not None)
check('the cursor starts in the middle', cursor(t) == (4, 4), str(cursor(t)))
pos = (4, 4)
for name, keys, d in (('arrows', 'RDLU', (0, 0)), ('WASD', 'ddw', (2, -1)), ('HJKL', 'hjj', (-1, 2)),
                      ('8 4 6 2', '6688', (2, -2))):
    for k in keys:
        send(t, ARROW.get(k, k), 0.05)
    run(t, 0.2)
    pos = (pos[0] + d[0], pos[1] + d[1])
    check('%s move the cursor' % name, cursor(t) == pos, '%s %s' % (cursor(t), pos))
balls = [(x, y) for y in range(9) for x in range(9) if g.board[y][x]]
fx, fy = balls[0]
tx, ty = next((x, y) for y in range(9) for x in range(9) if g.reachable(fx, fy, x, y))
go(t, pos, (fx, fy)); send(t, ' ')
check('Space takes a ball (shown in small letters)', t.lines()[origin()[0] + 2 * fy][origin()[1] + 4 * fx + 1].islower())
go(t, (fx, fy), (tx, ty)); send(t, ' ', 0.6)
g.move(fx, fy, tx, ty, 0, 0)
check('Space puts it: the board after the move is the model\'s', board(t) == flat(g))
send(t, 'n')
check('n hides the next balls', '(n - show)' in screen(t))
send(t, 'n')
check('n shows them again', '(n - show)' not in screen(t))
send(t, '?')
check('? shows the help', 'Move a ball to any cell' in screen(t))
send(t, 'x')
check('a key closes it', 'Move a ball to any cell' not in screen(t) and board(t) == flat(g))
t.send('q')
t.wait_exit(5)
check('q quits, the terminal as it was', t.exit_code() == 0 and t.terminal_restored())
t.cleanup()

# 3. a refused move and the bell; a line and its points; the pretender's bar
B = [0] * 81
for x in range(4):
    B[4 * 9 + x] = 1                                      # four reds on row 5, from the left
B[8 * 9 + 8] = 1                                          # the fifth, bottom right
B[0] = 2; B[1] = 3; B[9] = 3                              # a green shut in the top left corner
t = Terminal(['bash', SH, '-a', '-n', '-s', '7'], tag='lines-line', env=dict(ENV, LINES_BOARD=' '.join(map(str, B))))
wait_text(t, 'KING')
check('a given board is drawn', board(t) == B)
go(t, (4, 4), (0, 0)); send(t, ' ')
before = len(t.raw)
go(t, (0, 0), (5, 0)); send(t, ' ', 0.5)
check('an unreachable cell: the bell, nothing moves', b'\x07' in t.raw[before:] and board(t) == B)
send(t, 'b')
before = len(t.raw)
send(t, ' ', 0.5)
check('b: no bell then', b'\x07' not in t.raw[before:])
go(t, (5, 0), (8, 8)); send(t, ' ')
go(t, (8, 8), (4, 4)); send(t, ' ', 0.8)
lines = t.lines()
check('a line of five vanishes', all(board(t)[4 * 9 + x] == 0 for x in range(5)))
check('it scores 10', score(t) == '10', score(t))
check('and nothing comes after it', sum(1 for c in board(t) if c) == 3)
check('the pretender rises 2 of 20 (10 * 20 / 100)', lines[15][66:70] == '####' and lines[14][66:70].strip() == '')
check('the king stands full', all(lines[r][10:14] == '####' for r in range(6, 16)), repr(lines[6][10:14]))
t.send('q')
t.wait_exit(5)
t.cleanup()

# 4. the end of a game: the top ten, a name, kept; a new game; the mouse
B = [((x + 2 * y) % 7) + 1 for y in range(9) for x in range(9)]
B[8 * 9 + 6] = B[8 * 9 + 7] = 0                           # two cells free: the move fills them
t = Terminal(['bash', SH, '-n', '-s', '3'], tag='lines-end', env=dict(ENV, LINES_BOARD=' '.join(map(str, B))))
wait_text(t, 'KING')
by, bx = origin()
click = lambda x, y: '\x1b[<0;%d;%dM\x1b[<0;%d;%dm' % (bx + 4 * x + 2, by + 2 * y + 1, bx + 4 * x + 2, by + 2 * y + 1)
send(t, click(8, 8), 0.3)
send(t, click(7, 8), 1.0)
g = compare.Game(3, B); g.move(8, 8, 7, 8, 0, 0)
end = g.free == 0
check('the mouse takes and puts a ball', end and ('THE TOP TEN' in screen(t) or 'Name' in screen(t)))
check('the board full: the top ten', 'THE TOP TEN' in screen(t))
first = os.path.exists(os.path.join(HOME, '.lines'))
t.send('q')
t.wait_exit(5)
t.cleanup()
# a score to keep: a line first, then the end
B = [((x + 2 * y) % 7) + 1 for y in range(9) for x in range(9)]
for x in range(9):
    B[x] = 0
for x in range(4):
    B[x] = 5
B[8] = 5
B[8 * 9 + 6] = 0
t = Terminal(['bash', SH, '-a', '-n', '-s', '3'], tag='lines-top', env=dict(ENV, LINES_BOARD=' '.join(map(str, B))))
wait_text(t, 'KING')
go(t, (4, 4), (8, 0)); send(t, ' ')
go(t, (8, 0), (4, 0)); send(t, ' ', 0.6)
check('a line of five on the top row: 10', score(t) == '10', score(t))
send(t, 'r', 0.8)
check('r: the top ten, a name asked (10 > 0)', 'You are in the top ten!' in screen(t) and 'Name' in screen(t))
for ch in 'Tester':
    send(t, ch, 0.05)
send(t, '\r', 0.6)
check('the name in the top ten', re.search(r'2\. Tester +10', screen(t)) is not None)
top = open(os.path.join(HOME, '.lines')).read() if os.path.exists(os.path.join(HOME, '.lines')) else ''
check('kept in ~/.lines', top.splitlines()[:2] == ['100\tHandicap', '10\tTester'], repr(top[:40]))
send(t, ' ', 0.8)
check('Space: a new game', 'THE TOP TEN' not in screen(t) and sum(1 for c in board(t) if c) == 5)
t.send('q')
t.wait_exit(5)
t.cleanup()

# 5. animations on: a move walks, the selected ball bounces; a resize; Ctrl-Z and fg; Esc twice; Ctrl-C
t = Terminal(['bash', '--norc', '-i'], tag='lines-shell', env=ENV)
run(t, 0.5)
t.send('bash %s -a -s 99\r' % SH)
wait_text(t, 'KING')
g = compare.Game(99)
balls = [(x, y) for y in range(9) for x in range(9) if g.board[y][x]]
fx, fy = balls[-1]
targets = [(x, y) for y in range(9) for x in range(9) if g.reachable(fx, fy, x, y)]
tx, ty = max(targets, key=lambda p: abs(p[0] - fx) + abs(p[1] - fy))
go(t, (4, 4), (fx, fy)); send(t, ' ', 0.05)
seen = set()
for _ in range(12):
    seen.add(t.lines()[origin()[0] + 2 * fy][origin()[1] + 4 * fx + 1])
    run(t, 0.05)
check('the selected ball bounces', len(seen) == 2, str(seen))
go(t, (fx, fy), (tx, ty)); send(t, ' ', 1.5)
g.move(fx, fy, tx, ty, 0, 0)
check('it walks there: the board after it is the model\'s', board(t) == flat(g))
before = t.lines()
send(t, '\x1a', 0.5)
stopped = wait_text(t, 'Stopped|stopped', 5)
t.send('clear; fg\r')
run(t, 1.5)
check('Ctrl-Z stops it', stopped)
check('fg draws it again', t.lines()[1:23] == before[1:23])
send(t, '\x1b', 0.2); send(t, '\x1b', 0.5)
t.send('echo back$((20 + 22))\r')
check('Esc twice: back to the shell', wait_text(t, 'back42', 5))
t.send('exit\r')
t.wait_exit(5)
t.cleanup()

t = Terminal(['bash', SH, '-a', '-s', '5'], tag='lines-resize', env=ENV)
wait_text(t, 'KING')
first = board(t)


def resize(rows, cols):
    fcntl.ioctl(t.fd, termios.TIOCSWINSZ, struct.pack('HHHH', rows, cols, 0, 0))
    t.screen.resize(rows, cols)
    os.killpg(os.getpgid(t.pid), signal.SIGWINCH)
    run(t, 1)


resize(30, 100)
check('a bigger terminal: the board in its middle', board(t, 30, 100) == first)
resize(20, 100)
check('too small: it says so', 'at least 70x23' in screen(t))
resize(24, 80)
check('big enough again: the same board', board(t) == first)
t.send('\x03')
t.wait_exit(5)
check('Ctrl-C quits, the terminal as it was', t.exit_code() is not None and t.terminal_restored())
t.cleanup()

t = Terminal(['bash', SH, '-s', '5'], tag='lines-mouse', env=ENV)
wait_text(t, 'KING')
t.send('q')
t.wait_exit(5)
raw = bytes(t.raw)
check('colours: the mouse asked for, and let go at the end', b'\x1b[?1000h' in raw and raw.rfind(b'\x1b[?1000l') >
      raw.rfind(b'\x1b[?1000h'))
t.cleanup()

print('%d of %d failed' % (results.count(False), len(results)) if False in results else
      'all %d passed' % len(results))
sys.exit(0 if all(results) else 1)
