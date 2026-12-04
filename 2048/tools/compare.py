#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - plays the same commands on 2048.sh (GAME2048_TEST=1) and on a model of the game written
here the way the original's JavaScript (Gabriele Cirulli, 2014) does a move: every tile, from the far side,
goes as far as it can, and merges with the tile it meets if that one has the same number and was not made
by a merge in this move. The state after every command must be the same.

The new tile comes from the generator 2048.sh uses (a 31-bit LCG, its high 15 bits): first the number,
2 or (one time in ten) 4, then one of the empty cells, counted row by row.

usage: compare.py [-v] [--seed S] COMMANDS      commands: U D L R moves, N new game, K keep going
       compare.py [-v] --random N [--seed S]     N random games of random length; some begin from a board
                                                 near a win or near the end
       compare.py [-v] --cases                   boards that test the rules one by one
(the exit status is 0 when everything is the same)
"""
import os, random, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.environ.get('GAME2048_SH', os.path.join(HERE, '..', '2048.sh'))
SIZE = 4
VECTORS = {'U': (0, -1), 'R': (1, 0), 'D': (0, 1), 'L': (-1, 0)}


class Game:
    def __init__(self, seed, board=None):
        self.rng = seed & 0x7fffffff
        self.board_given = board
        self.new_game()

    def rnd(self, n):
        self.rng = (self.rng * 1103515245 + 12345) & 0x7fffffff
        return (self.rng >> 16) % n

    def cell(self, x, y):
        return self.grid[y * SIZE + x]

    def add_tile(self):
        empty = [i for i in range(SIZE * SIZE) if not self.grid[i]]
        self.new = -1
        if not empty:
            return
        value = 2 if self.rnd(10) else 4
        self.new = empty[self.rnd(len(empty))]
        self.grid[self.new] = value

    def new_game(self):
        self.score, self.gained, self.won, self.keep, self.over, self.moved, self.new = 0, 0, 0, 0, 0, 0, -1
        if self.board_given:
            self.grid, self.board_given = list(self.board_given), None
            self.over = 0 if self.moves_available() else 1
            return
        self.grid = [0] * (SIZE * SIZE)
        self.add_tile()
        self.add_tile()

    def moves_available(self):
        if 0 in self.grid:
            return True
        for y in range(SIZE):
            for x in range(SIZE):
                v = self.cell(x, y)
                for dx, dy in VECTORS.values():
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < SIZE and 0 <= ny < SIZE and self.cell(nx, ny) == v:
                        return True
        return False

    def terminated(self):
        return self.over or (self.won and not self.keep)

    def move(self, d):
        """GameManager.prototype.move of the original"""
        self.moved, self.gained = 0, 0
        if self.terminated():
            self.new = -1
            return
        vx, vy = VECTORS[d]
        xs, ys = list(range(SIZE)), list(range(SIZE))
        if vx == 1:
            xs.reverse()
        if vy == 1:
            ys.reverse()
        merged = set()
        for x in xs:
            for y in ys:
                v = self.cell(x, y)
                if not v:
                    continue
                px, py = x, y                         # findFarthestPosition
                nx, ny = x + vx, y + vy
                while 0 <= nx < SIZE and 0 <= ny < SIZE and not self.cell(nx, ny):
                    px, py = nx, ny
                    nx, ny = nx + vx, ny + vy
                inside = 0 <= nx < SIZE and 0 <= ny < SIZE
                if inside and self.cell(nx, ny) == v and (nx, ny) not in merged:
                    self.grid[ny * SIZE + nx] = 2 * v
                    self.grid[y * SIZE + x] = 0
                    merged.add((nx, ny))
                    self.gained += 2 * v
                    if 2 * v == 2048:
                        self.won = 1
                    self.moved = 1
                elif (px, py) != (x, y):
                    self.grid[py * SIZE + px] = v
                    self.grid[y * SIZE + x] = 0
                    self.moved = 1
        self.score += self.gained
        self.new = -1
        if self.moved:
            self.add_tile()
            if not self.moves_available():
                self.over = 1
        else:
            self.gained = 0

    def command(self, c):
        if c in VECTORS:
            self.move(c)
            return
        if c == 'N':
            self.new_game()
        elif c == 'K' and self.terminated() and self.won and not self.over:
            self.keep = 1
        self.moved, self.gained, self.new = 0, 0, -1

    def dump(self):
        out = ['\037 %d %d %d %d %d %d %d' % (self.score, self.gained, self.moved, self.won, self.keep,
                                               self.over, self.new)]
        for y in range(SIZE):
            out.append(' '.join(str(self.cell(x, y)) for x in range(SIZE)))
        return out


def model(commands, seed, board=None):
    g = Game(seed, board)
    g.new = -1
    out = g.dump()
    for c in commands:
        g.command(c)
        out += g.dump()
    return out


def script(commands, seed, board=None):
    env = dict(os.environ, GAME2048_TEST='1')
    env.pop('GAME2048_BOARD', None)
    if board:
        env['GAME2048_BOARD'] = ' '.join(map(str, board))
    p = subprocess.run(['bash', SH, '-s', str(seed)], input=commands, capture_output=True, text=True, env=env)
    return p.stdout.splitlines() + (['stderr: ' + p.stderr.strip()] if p.stderr.strip() else [])


def same(commands, seed, board=None, verbose=False):
    a, b = model(commands, seed, board), script(commands, seed, board)
    if a == b:
        return True, ''
    for i, (x, y) in enumerate(zip(a, b)):
        if x != y:
            step = i // (SIZE + 1)
            why = 'after %d commands (%r): model %r, 2048.sh %r' % (step, commands[step - 1:step] if step else '', x, y)
            break
    else:
        why = 'lengths %d and %d' % (len(a), len(b))
    if verbose:
        why += '\n  model:  ' + ' | '.join(a[-10:]) + '\n  script: ' + ' | '.join(b[-10:])
    return False, why


CASES = [  # (what it tests, board, commands)
    ('2 2 2 2 left: 4 4, a merged tile does not merge again', [2, 2, 2, 2] + [0] * 12, 'L'),
    ('4 2 2 left: 4 4', [4, 2, 2, 0] + [0] * 12, 'L'),
    ('2 2 4 left: 4 4', [2, 2, 4, 0] + [0] * 12, 'L'),
    ('2 2 2 right: the two nearer the wall merge', [2, 2, 2, 0] + [0] * 12, 'R'),
    ('8 8 16 0 down a column', [8, 0, 0, 0, 8, 0, 0, 0, 16, 0, 0, 0, 0, 0, 0, 0], 'D'),
    ('2 4 2 4 does not move', [2, 4, 2, 4] + [0] * 12, 'LR'),
    ('1024 + 1024: a win stops the game, K goes on', [1024, 1024] + [0] * 14, 'LRKR'),
    ('a win, then N: a new game', [1024, 1024] + [0] * 14, 'LUN'),
    ('a full board with a move left', [2, 4, 2, 4, 4, 2, 4, 2, 2, 4, 2, 4, 4, 2, 4, 4], 'LUDR'),
    ('a full board, no move: over at once', [2, 4, 2, 4, 4, 2, 4, 2, 2, 4, 2, 4, 4, 2, 4, 2], 'LRUDN'),
    ('the last move fills the board: game over', [2, 4, 2, 4, 4, 2, 4, 2, 2, 4, 2, 4, 4, 2, 0, 8], 'LRK'),
    ('a win and the end in one move: game over', [2, 4, 2, 4, 4, 2, 4, 2, 2, 4, 2, 4, 1024, 1024, 8, 16], 'LUK'),
    ('two wins: the second makes no stop', [1024, 1024, 1024, 1024] + [0] * 12, 'LKL'),
    ('big tiles', [65536, 65536, 0, 0, 32768, 0, 0, 32768] + [0] * 8, 'LRUD'),
]


def random_board(rng):
    """a board near a win or near the end of a game"""
    kind = rng.random()
    if kind < 0.5:
        vals = [0, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024]
        return [rng.choice(vals) for _ in range(16)]
    board = [rng.choice([2, 4, 8, 16, 32]) for _ in range(16)]
    for _ in range(rng.randint(0, 2)):
        board[rng.randrange(16)] = 0
    return board


def main():
    args = sys.argv[1:]
    verbose = '-v' in args
    if verbose:
        args.remove('-v')
    seed = 1
    if '--seed' in args:
        i = args.index('--seed')
        seed = int(args[i + 1])
        del args[i:i + 2]
    bad = 0
    if args and args[0] == '--cases':
        for what, board, commands in CASES:
            ok, why = same(commands, seed, board, verbose)
            bad += not ok
            print('%s %-56s %s' % ('ok  ' if ok else 'FAIL', what, why))
    elif args and args[0] == '--random':
        rng = random.Random(seed)
        for n in range(int(args[1])):
            s = rng.randrange(1 << 31)
            length = rng.choice([20, 100, 400, 1500])
            commands = ''.join(rng.choice('UDLR' * 30 + 'NK') for _ in range(length))
            board = None
            if rng.random() < 0.4:
                board = random_board(rng)
            ok, why = same(commands, s, board, verbose)
            bad += not ok
            print('%3d seed %d, %d commands%s: %s' % (n, s, length, ', a board' if board else '',
                                                      'same' if ok else 'DIFFERENT ' + why))
    elif args:
        ok, why = same(args[0], seed, None, verbose)
        bad += not ok
        print('same' if ok else 'DIFFERENT ' + why)
    else:
        print(__doc__)
        return 2
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
