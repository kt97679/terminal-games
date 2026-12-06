#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - the original TET85.SAV (tet85orig.py, in rt11play's PDP-11) and tet85.sh's test mode
(TET85_TEST=1) on the same scripts: their output, byte for byte, \\037 at every look at the keyboard, the echo
of the lines typed, and TET.DAT as each left it.

    compare.py --random N [--seed S]    N scripts of random keys
    compare.py --bot N [--seed S]       N runs of a player that reads the original's memory and fills rows
    compare.py --script FILE [-v]       one script
"""
import argparse, os, random, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import tet85orig

SH = os.path.join(HERE, '..', 'tet85.sh')
KEYS = [55, 56, 57, 32, 53, 52, 49, 48, 50, 13, 65, 0o33]
R5 = 0o37422                                   # the program's globals under rt11play
NXT = [0, 1, 8, 9, 10, 11, 14, 17, 2, 3, 4, 12, 13, 5, 15, 16, 6, 18, 19, 7]
CELLS = {}                                     # orientation -> its four (dx, dy)


def dat_line(rng):
    """a TET.DAT: 20 records, the named ones first, scores falling (now and then over 32767); or none"""
    if rng.random() < 0.3:
        return None
    b = bytearray()
    n = rng.randint(0, 20)
    score = rng.randint(100, 3000) if rng.random() < 0.8 else rng.randint(40000, 65535)
    for i in range(20):
        if i < n:
            name = ''.join(rng.choice('ABCDEFGHIJKLMNOPQRSTUVWXYZ 0') for _ in range(rng.randint(1, 16)))
            name = name[0].replace(' ', 'Q') + name[1:]
            rec = name.ljust(16).encode() + rng.randint(0, 9).to_bytes(2, 'little') + score.to_bytes(2, 'little')
            score = max(0, score - rng.randint(0, 300))
        else:
            rec = b' ' * 16 + bytes(4)
        b += rec
    return 'D ' + ' '.join(str(x) for x in b)


def tail(rng, last):
    """the name and the answer, as "k" lines: a name (or none), Return; Y (another game) or not"""
    k = []
    for _ in range(rng.randint(0, 20)):
        k.append(rng.choice([65, 66, 67, 97, 98, 32, 49, 127, 21]))
    k += [13]
    if last:
        k += rng.choice([[78, 13], [110, 13], [13], [65, 89, 13]])
    else:
        k += rng.choice([[89, 13], [121, 13], [89, 69, 83, 13]])
    return ['k %d' % c for c in k]


def random_script(rng):
    lines, i = [], rng.randint(2, 40)
    lines.append('t %d %d' % (i, rng.choice([32, 13, 65])))
    i += rng.randint(1, 40)
    lines.append('t %d %d' % (i, rng.choice(range(46, 60))))
    end = rng.randint(2000, 12000)
    while i < end:
        i += rng.randint(1, 12)
        lines.append('t %d %d' % (i, rng.choice(KEYS)))
    d = dat_line(rng)
    return ([d] if d else []) + lines + tail(rng, False) + tail(rng, True) + ['e %d' % (end + 3000)]


class Bot:
    """reads the glass and the piece at every look of the game's: for a new piece the place (an orientation and
    a column) that leaves the glass lowest with the fewest holes; then turns, steps and drops to it. Now and
    then a key at random; at the level question a level, then Return (needed after a game: RT-11's line mode).
    After a while it only drops, and the game ends"""
    def __init__(self, rng):
        self.rng, self.target, self.mark, self.lvl, self.dropped = rng, None, None, None, False
        self.quit = rng.randint(300, 4000)          # then drops only: the game ends, with a score

    def __call__(self, m):
        pc = m.r[7]
        if pc == 0o16644:                          # the title
            return 32 if m.looks > 2 + self.rng.randint(0, 3) else None
        if pc == 0o14424:                          # the level: a digit, then Return
            if self.lvl is None:
                self.lvl = self.rng.choice([48, 48, 49, 50, 51, 53, 57])
                return self.lvl
            self.lvl = None
            return 13
        if pc != 0o10400:
            return None
        if m.looks > self.quit:
            return 53
        rb = lambda a: m.rb(R5 + a)
        rw = lambda a: (lambda v: v - 65536 if v > 32767 else v)(m.rw(R5 + a))
        shape, x, y = rw(0o1242), rw(0o1250), rw(0o1252)
        field = [[rb(0o530 + 22 * i + j) for j in range(22)] for i in range(12)]
        mark = sum(map(sum, field))                # (it changes as a piece lands)
        if mark != self.mark or self.target is None:
            self.mark, self.dropped = mark, False
            self.target = self.place(field, shape)
        if self.dropped:                           # (a key after a drop would still move it)
            return None
        if self.rng.random() < 0.015:
            return self.rng.choice([49, 49, 52, 48, 55, 57, 56])
        ts, tx = self.target
        if shape != ts:
            return 56
        if x < tx:
            return 57
        if x > tx:
            return 55
        if self.rng.random() < 0.7:
            self.dropped = True
            return 53
        return None

    def place(self, field, shape):
        best, k = None, shape
        for _ in range(4):
            for x in range(1, 11):
                if not self.fits(field, k, x, 2):     # (a turn needs a row fallen, some)
                    continue
                y = 2
                while self.fits(field, k, x, y + 1):
                    y += 1
                f = [col[:] for col in field]
                for dx, dy in CELLS[k]:
                    f[x + dx][y + dy] = 1
                full = sum(all(f[i][j] for i in range(1, 11)) for j in range(1, 21))
                hs = [21 - min(j for j in range(1, 22) if f[i][j]) for i in range(1, 11)]
                holes = sum(1 for i in range(1, 11) for j in range(1, 21) if not f[i][j] and any(f[i][1:j]))
                bump = sum(abs(hs[i] - hs[i + 1]) for i in range(9))
                score = 0.76 * full - 0.51 * sum(hs) - 0.36 * holes - 0.18 * bump + 0.01 * self.rng.random()
                if best is None or score > best[0]:
                    best = (score, k, x)
            k = NXT[k]
        return (best[1], best[2]) if best else (shape, 5)

    @staticmethod
    def fits(field, k, x, y):
        for dx, dy in CELLS[k]:
            if not (0 <= x + dx <= 11 and 0 <= y + dy <= 21) or field[x + dx][y + dy]:
                return False
        return True


def cells():
    m = tet85orig.Machine(['e 0'], '/tmp')
    try:
        for _ in range(10_000_000):
            m.step()
    except tet85orig.Stop:
        pass
    s = lambda a: (lambda v: v - 65536 if v > 32767 else v)(m.rw(a))
    for k in range(1, 20):
        b = R5 + 0o26 + 16 * k
        CELLS[k] = [(s(b + 2 * i), s(b + 8 + 2 * i)) for i in range(4)]


def run_sh(script):
    p = subprocess.run(['bash', SH], input=('\n'.join(script) + '\n').encode(), capture_output=True,
                       env=dict(os.environ, TET85_TEST='1'), timeout=3600)
    out, dat = p.stdout, None
    while b'\x1eD' in out:                     # the tables tet85.sh saved, taken out of the output: the last
        a = out.index(b'\x1eD')
        e = out.index(b'\n', a)
        dat = bytes(int(x) for x in out[a + 2:e].split())
        out = out[:a] + out[e + 1:]
    return out, dat, p.stderr.decode()


def one(script, verbose=False, player=None):
    out, dat, played = tet85orig.run(script, full=True, player=player)
    if played:
        script = [l for l in script if not l.startswith('e ')] + played + [l for l in script if l.startswith('e ')]
    sh, shdat, err = run_sh(script)
    d0 = None
    for l in script:
        if l.startswith('D '):
            d0 = bytes(int(x) for x in l[2:].split())
    same = out == sh and (shdat or d0) == dat
    if not same and verbose:
        i = next((k for k in range(min(len(out), len(sh))) if out[k] != sh[k]), min(len(out), len(sh)))
        print('first difference at byte %d (look %d):' % (i, out[:i].count(31)))
        print('  original:', repr(out[max(0, i - 150):i + 80]))
        print('  tet85.sh:', repr(sh[max(0, i - 150):i + 80]))
        if out == sh:
            print('  the screens the same; TET.DAT differs:', dat[:60] if dat else None, shdat[:60] if shdat else None)
    if err:
        print(err[-2000:])
    return same, out, script


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--random', type=int)
    ap.add_argument('--bot', type=int)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--script')
    ap.add_argument('-v', action='store_true')
    a = ap.parse_args()
    if a.script:
        same, out, _ = one(open(a.script).read().splitlines(), True)
        print('same' if same else 'DIFFERENT')
        sys.exit(0 if same else 1)
    cells()
    n = a.random or a.bot or 0
    bad = looks = rows = games = 0
    for k in range(n):
        rng = random.Random(a.seed * 1000 + k)
        if a.random:
            script, player = random_script(rng), None
        else:
            d = dat_line(rng)
            script = ([d] if d else []) + tail(rng, False) + tail(rng, True) + ['e 30000']
            player = Bot(rng)
        same, out, script = one(script, a.v, player)
        r = max([int(x) for x in re.findall(rb'FULL LINES: *(\d+)', out)] or [0])
        g = out.count(b'ONCE MORE')
        looks += out.count(31); rows = max(rows, r); games += g
        print('%3d: %s (%d looks, %d the most lines, %d games over)' % (k, 'same' if same else 'DIFFERENT',
                                                                     out.count(31), r, g))
        if not same:
            bad += 1
            open('/tmp/tet85-failed-%d.txt' % k, 'w').write('\n'.join(script) + '\n')
    print('%d of %d the same; %d looks, %d lines at most, %d games over' % (n - bad, n, looks, rows, games))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
