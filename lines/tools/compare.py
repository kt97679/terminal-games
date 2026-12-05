#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - lines.sh against the original's rules.

--original: the three games Alex Rembish recorded from LINES.EXE itself (his tests/fixtures/games.json, fetched
by fetch.sh): every move of them must be legal in lines.sh too (so its board went as the original's did: the
random numbers, where the balls landed, the lines) and the final score must be the original's.

--random N: N games of random moves - some making lines on purpose, some refused (an unreachable cell), with
thinking times from a second to hours, across midnight and 18:12:16 - and from crafted boards (few colours, so
long lines and crosses; nearly full, so the end and fewer than three balls to come) played on lines.sh and on a
model written here from the reconstruction's notes (re/NOTES.md): the state before every move and at the end
must be the same.

usage: compare.py [-v] --original | --random N [--seed S]      (the exit status is 0 when all is the same)
"""
import json, os, random, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.environ.get('LINES_SH', os.path.join(HERE, '..', 'lines.sh'))
GAMES = os.path.join(HERE, 'original', 'games.json')
DAY = 8640000                       # hundredths of a second


class Game:
    """the original's game logic, after re/NOTES.md; board[y][x], x, y = 0..8"""

    def __init__(self, seed, board=None):
        self.seed = seed
        self.board = [[0] * 9 for _ in range(9)]
        self.free, self.balls, self.score, self.next = 81, 0, 0, []
        self.colour, self.lines = 0, []                         # lines: the count of each scoring move
        self.next_colours()
        while self.free != 76:
            self.place(lambda: self.random(7) + 1)
            self.check(*self.last)
        if board:
            self.board = [list(board[9 * y:9 * y + 9]) for y in range(9)]
            self.balls = sum(1 for c in board if c)
            self.free = 81 - self.balls

    def random(self, n):                                       # System.Random
        self.seed = (self.seed * 0x08088405 + 1) & 0xffffffff
        return (self.seed >> 16) % n

    def next_colours(self):
        self.next = []
        for _ in range(min(self.free, 3)):
            self.colour = self.random(7) + 1
            self.next.append(self.colour)

    def place(self, colour):
        """Random(80), then on to the next free cell; the colour after the position (place_random draws it)"""
        k = self.random(80)
        while self.board[k // 9][k % 9]:
            k = (k + 1) % 81
        self.last = (k % 9, k // 9)
        self.colour = colour if isinstance(colour, int) else colour()
        self.board[k // 9][k % 9] = self.colour
        self.balls += 1
        self.free -= 1

    def check(self, x, y):
        """every run of 5 or more of self.colour on the four lines through (x, y); the count has a cross's
        centre once per line"""
        cells, count = [], 0
        lines = [[(k, y) for k in range(9)], [(x, k) for k in range(9)],
                 [(k, x + y - k) for k in range(9)], [(k, k + y - x) for k in range(9)]]
        for line in lines:
            run = []
            for cx, cy in line + [(None, None)]:
                if cx is not None and 0 <= cy < 9 and self.board[cy][cx] == self.colour:
                    run.append((cx, cy))
                    continue
                if len(run) >= 5:
                    cells += run
                    count += len(run)
                run = []
        for cx, cy in set(cells):
            self.board[cy][cx] = 0
            self.free += 1
        return count

    def reachable(self, fx, fy, tx, ty):
        if not self.board[fy][fx] or self.board[ty][tx]:
            return False
        seen, todo = {(fx, fy)}, [(fx, fy)]
        while todo:
            x, y = todo.pop()
            for nx, ny in ((x, y - 1), (x, y + 1), (x - 1, y), (x + 1, y)):
                if 0 <= nx < 9 and 0 <= ny < 9 and (nx, ny) not in seen and not self.board[ny][nx]:
                    if (nx, ny) == (tx, ty):
                        return True
                    seen.add((nx, ny))
                    todo.append((nx, ny))
        return False

    @staticmethod
    def clock(c):
        """GetTime as the original summed it: the seconds in 16 bits, then the hundredths"""
        c %= DAY
        return ((c // 360000 * 3600 + c // 6000 % 60 * 60 + c // 100 % 60) & 0xffff) * 100 + c % 100

    @staticmethod
    def points(n, t0, t1):
        t = Game.clock(t1) - Game.clock(t0)
        if t < 0:
            t += DAY
        f2 = max(0, 2 * 3000000 - t)                            # f * 3000000
        k = (n - 5) ** 2 + 5
        return (2 * k * f2 + 3000000) // 6000000                # Round, a half up

    def move(self, fx, fy, tx, ty, t0, t1):
        assert self.reachable(fx, fy, tx, ty)
        self.colour = self.board[fy][fx]
        self.board[fy][fx], self.board[ty][tx] = 0, self.colour
        n = self.check(tx, ty)
        if n < 5:
            for c in list(self.next):
                if self.free:
                    self.place(c)
                self.check(*self.last)
            self.next_colours()
        else:
            self.lines.append(n)
            self.score = (self.score + self.points(n, t0, t1)) & 0xffff

    def state(self):
        return json.dumps({'seed': self.seed, 'board': self.board, 'next': self.next, 'score': self.score,
                           'free': self.free, 'balls': self.balls}, separators=(',', ':'))


def run_script(seed, lines, board=None):
    env = dict(os.environ, LINES_TEST='1')
    env.pop('LINES_BOARD', None)
    if board:
        env['LINES_BOARD'] = ' '.join(map(str, board))
    p = subprocess.run(['bash', SH, '-s', str(seed)], input=''.join(l + '\n' for l in lines),
                       capture_output=True, text=True, env=env)
    return p.stdout.splitlines(), p.stderr.strip()


def region(g, fx, fy):
    """the empty cells the ball at (fx, fy) can reach"""
    seen, todo = set(), [(fx, fy)]
    while todo:
        x, y = todo.pop()
        for nx, ny in ((x, y - 1), (x, y + 1), (x - 1, y), (x + 1, y)):
            if 0 <= nx < 9 and 0 <= ny < 9 and (nx, ny) not in seen and not g.board[ny][nx]:
                seen.add((nx, ny))
                todo.append((nx, ny))
    return seen


def bot_moves(g):
    """the moves a greedy player likes best: the longest run of its colour through the cell it goes to"""
    best, out = 0, []
    for fy in range(9):
        for fx in range(9):
            c = g.board[fy][fx]
            if not c:
                continue
            g.board[fy][fx] = 0
            for tx, ty in region(g, fx, fy) - {(fx, fy)}:
                n = 0
                for dx, dy in ((1, 0), (0, 1), (1, 1), (1, -1)):
                    run = 1
                    for s in (1, -1):
                        x, y = tx + s * dx, ty + s * dy
                        while 0 <= x < 9 and 0 <= y < 9 and g.board[y][x] == c:
                            run, x, y = run + 1, x + s * dx, y + s * dy
                    n = max(n, run)
                if n > best:
                    best, out = n, []
                if n == best:
                    out.append((fx, fy, tx, ty))
            g.board[fy][fx] = c
    return out


def play(rng, seed, board=None, length=400):
    """a game on the model: the commands, and the states before every move and at the end"""
    g = Game(seed, board)
    lines, states, clock = [], [], rng.randrange(DAY)
    for _ in range(length):
        if g.free == 0:
            break
        moves = []
        if rng.random() < 0.85:
            moves = bot_moves(g)
        if not moves:
            balls = [(x, y) for y in range(9) for x in range(9) if g.board[y][x]]
            empty = [(x, y) for y in range(9) for x in range(9) if not g.board[y][x]]
            rng.shuffle(balls)
            for fx, fy in balls:
                targets = [(tx, ty) for tx, ty in empty if g.reachable(fx, fy, tx, ty)]
                if targets:
                    moves = [(fx, fy) + rng.choice(targets)]
                    break
        if not moves:
            break                                               # no ball can move (it happens)
        fx, fy, tx, ty = rng.choice(moves)
        if rng.random() < 0.1:                                  # a refused attempt first
            blocked = [(x, y) for y in range(9) for x in range(9)
                       if not g.board[y][x] and not g.reachable(fx, fy, x, y)]
            if blocked:
                bx, by = rng.choice(blocked)
                lines.append('X %d %d %d %d' % (fx + 1, fy + 1, bx + 1, by + 1))
        r = rng.random()                                        # hundredths: mostly seconds, now and then hours
        think = (rng.randrange(50, 6000) if r < 0.7 else rng.randrange(6000, 180000) if r < 0.85 else
                 rng.randrange(180000, 6500000) if r < 0.95 else rng.randrange(DAY))
        t0 = clock
        if rng.random() < 0.05:                                 # just before midnight or 18:12:16
            t0 = rng.choice([DAY - rng.randrange(1, 3000), 6553600 - rng.randrange(1, 3000)])
        t1 = (t0 + think) % DAY
        clock = (t1 + rng.randrange(1, 300)) % DAY
        states.append(g.state())
        lines.append('%d %d %d %d %d %d' % (fx + 1, fy + 1, tx + 1, ty + 1, t0, t1))
        g.move(fx, fy, tx, ty, t0, t1)
    states.append(g.state())
    return lines, states, g


def crafted(rng):
    kind = rng.random()
    if kind < 0.35:                                             # lines through one empty cell: crosses, long lines
        c = rng.randint(1, 7)
        board = [rng.choice([0, 0, 0, rng.randint(1, 7)]) for _ in range(81)]
        board = [0 if v == c else v for v in board]
        x0, y0 = rng.randrange(9), rng.randrange(9)
        board[y0 * 9 + x0] = 0
        for dx, dy in rng.sample([(1, 0), (0, 1), (1, 1), (1, -1)], rng.randint(1, 4)):
            for side in (1, -1):
                for k in range(1, rng.randint(2, 8) + 1):
                    x, y = x0 + side * k * dx, y0 + side * k * dy
                    if 0 <= x < 9 and 0 <= y < 9 and (x, y) != (x0, y0):
                        board[y * 9 + x] = c
        empty = [i for i in range(81) if not board[i] and i != y0 * 9 + x0]
        if empty:
            board[rng.choice(empty)] = c                        # the ball to bring
        return board
    if kind < 0.65:                                              # few colours: long lines, crosses
        colours = rng.sample(range(1, 8), rng.randint(1, 3))
        fill = rng.uniform(0.3, 0.6)
        return [rng.choice(colours) if rng.random() < fill else 0 for _ in range(81)]
    board = [rng.randint(1, 7) for _ in range(81)]              # nearly full: the end
    for i in rng.sample(range(81), rng.randint(2, 6)):
        board[i] = 0
    return board


def original(verbose):
    if not os.path.exists(GAMES):
        print('no %s: run fetch.sh first' % GAMES)
        return 2
    bad = 0
    for g in json.load(open(GAMES)):
        out, err = run_script(g['seed'], [' '.join(map(str, m)) for m in g['moves']])
        score = json.loads(out[-1])['score'] if out and not err else None
        ok = score == g['score']
        bad += not ok
        print('%s game %d: %d moves, the original scored %d, lines.sh %s %s' % (
            'ok  ' if ok else 'FAIL', g['seed'], len(g['moves']), g['score'], score, err))
    return 1 if bad else 0


def randoms(n, seed, verbose):
    rng, bad, total = random.Random(seed), 0, 0
    stats = dict.fromkeys(['lines', '6 or more', 'crosses (10 or more)', 'games to the end'], 0)
    for i in range(n):
        s = rng.randrange(1 << 32)
        board = crafted(rng) if rng.random() < 0.4 else None
        lines, want, g = play(rng, s, board, rng.choice([30, 150, 400]))
        total += len(lines)
        stats['lines'] += len(g.lines)
        stats['6 or more'] += sum(1 for n in g.lines if n >= 6)
        stats['crosses (10 or more)'] += sum(1 for n in g.lines if n >= 10)
        stats['games to the end'] += g.free == 0
        got, err = run_script(s, lines, board)
        same = got == want and not err
        bad += not same
        why = ''
        if not same:
            k = next((j for j, (a, b) in enumerate(zip(want, got)) if a != b), min(len(want), len(got)))
            why = 'state %d of %d: %s' % (k, len(want), err or '')
            if verbose and k < len(want):
                why += '\n  model %s\n  bash  %s' % (want[k], got[k] if k < len(got) else '-')
        score = json.loads(want[-1])['score']
        print('%3d seed %d%s, %d moves, score %d: %s' % (i, s, ', a board' if board else '', len(want) - 1, score,
                                                        'same' if same else 'DIFFERENT ' + why))
    print('%d commands; %s' % (total, ', '.join('%s %d' % kv for kv in stats.items())))
    return 1 if bad else 0


def main():
    args = sys.argv[1:]
    verbose = '-v' in args
    seed = int(args[args.index('--seed') + 1]) if '--seed' in args else 1
    if '--original' in args:
        return original(verbose)
    if '--random' in args:
        return randoms(int(args[args.index('--random') + 1]), seed, verbose)
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main())
