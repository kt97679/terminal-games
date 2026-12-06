#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - the original STADO.SAV (stadoorig.py, in rt11play's PDP-11) and stado.sh's test mode
(STADO_TEST=1) on the same scripts: their output, byte for byte, with \\037 at every look at the keyboard and the
echo of the lines typed.

    compare.py --random N [--seed S]    N scripts of random lines: numbers, 0 and the answers, wrong ones
    compare.py --bot N [--seed S]       N games of a player that reads the original's memory and leads the
                                        turtle whose turn it is to the exit
    compare.py --script FILE [-v]       one script
"""
import argparse, os, random, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import stadoorig

SH = os.path.join(HERE, '..', 'stado.sh')
GLOBALS = 0o30022                              # where the runtime keeps the globals' base
T = {1: [1, 2, 3, 4], 2: [8, 7, 6, 5], 3: [1, 2, 5, 6], 4: [8, 7, 4, 3], 5: [1, 3, 5, 7], 6: [8, 6, 4, 2],
     7: [1, 4, 6, 7], 8: [8, 5, 3, 2]}           # the turtles each source attracts (the program's table)
WAY = {1: 'up', 2: 'up', 3: 'right', 4: 'right', 5: 'down', 6: 'down', 7: 'left', 8: 'left'}


def start(rng):
    """the first question, as "t" lines: a few looks, maybe a key typed and taken back, Y or another, Return"""
    lines, i = [], rng.randint(1, 30)
    if rng.random() < 0.2:
        lines.append('t %d %d' % (i, rng.choice([65, 89, 49])))
        i += rng.randint(1, 5)
        lines.append('t %d %d' % (i, rng.choice([127, 21])))
        i += rng.randint(1, 5)
    if rng.random() < 0.7:
        lines.append('t %d %d' % (i, rng.choice([89, 89, 78, 121, 32])))
        i += rng.randint(1, 5)
    lines.append('t %d 13' % i)
    return lines, rng.random() < 0.5 and any(l.endswith(' 89') for l in lines)


def a_line(rng):
    r = rng.random()
    if r < 0.75:
        s = str(rng.randint(1, 8))
    elif r < 0.85:
        s = rng.choice(['9', '-3', '+4', ',5', ' 7', '12abc', 'abc', '', '99999', '32767', '-32768', '32768',
                        '4 5', '\x7f3', '7\x7f2', '1\x155', '00006', '-0'])
    else:
        return '0\r' + rng.choice(['N', 'Y', '', 'YES', 'n', ' Y', 'N']) + '\r'
    return s + '\r'


def random_script(rng):
    lines, rules = start(rng)
    keys = ''
    if rules:
        keys += rng.choice(['5', '', 'a', '1\x7f2']) + '\r' + ('7\r' if rng.random() < 0.3 else '')
    for _ in range(rng.randint(5, 120)):
        keys += a_line(rng)
    return lines + ['k %d' % ord(c) for c in keys]


class Bot:
    """at every read: leads the turtle whose turn it is towards the exit (column 15, then down) by a source that
    attracts it and that it sees; else, or now and then, a source at random; 0 and N now and then"""
    def __init__(self, rng):
        self.rng, self.q, self.n = rng, [], 0

    def __call__(self, m):
        if not self.q:
            self.q = list(self.line(m))
        return ord(self.q.pop(0))

    def line(self, m):
        out = bytes(m.term.out[-40:])
        self.n += 1
        if out.endswith(b'[Y]'):
            return ('Y' if self.n > 400 else self.rng.choice(['N', 'N', 'N', 'Y'])) + '\r'
        if self.n > 400:
            return '0\r'
        if b'<BK>' in bytes(m.term.out[-60:]):
            return '1\r'
        r5 = m.rw(GLOBALS)
        s = lambda a: (lambda v: v - 65536 if v > 32767 else v)(m.rw(r5 + a))
        x = {t: s(2 * t - 2) for t in range(1, 9)}
        y = {t: s(0o16 + 2 * t) for t in range(1, 9)}
        nxt = s(0o1114)
        if self.rng.random() < 0.03:
            return '0\r'
        if self.rng.random() < 0.15 or not 1 <= nxt <= 8 or x[nxt] < 0:
            return '%d\r' % self.rng.randint(1, 8)
        t = nxt
        want = 'right' if x[t] < 15 else 'left' if x[t] > 15 else 'down'
        if want == 'down' and y[t] < 15 and self.rng.random() < 0.2:
            want = self.rng.choice(['up', 'left'])
        srcs = [k for k in T if t in T[k] and WAY[k] == want]
        return '%d\r' % self.rng.choice(srcs)


def run_sh(script):
    p = subprocess.run(['bash', SH], input=('\n'.join(script) + '\n').encode(), capture_output=True,
                       env=dict(os.environ, STADO_TEST='1'), timeout=3600)
    return p.stdout, p.stderr.decode()


def one(script, verbose=False, player=None):
    out, played = stadoorig.run(script, full=True, player=player)
    if played:
        script = script + played
    sh, err = run_sh(script)
    same = out == sh
    if not same and verbose:
        i = next((k for k in range(min(len(out), len(sh))) if out[k] != sh[k]), min(len(out), len(sh)))
        print('first difference at byte %d (look %d):' % (i, out[:i].count(31)))
        print('  original:', repr(out[max(0, i - 150):i + 80]))
        print('  stado.sh:', repr(sh[max(0, i - 150):i + 80]))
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
    n = a.random or a.bot or 0
    bad = moves = won = ends = 0
    for k in range(n):
        rng = random.Random(a.seed * 1000 + k)
        if a.random:
            script, player = random_script(rng), None
        else:
            script, player = start(rng)[0], Bot(rng)
        same, out, script = one(script, a.v, player)
        w = max([int(x) for x in re.findall(rb'\x1bH\x77\x79\x69\x67\x72\x61\x6e\x6f: (\d+)', out)] or [0])
        e = out.count(b'\x07\x1bH')
        moves += out.count(b'\x1bY3 '); won = max(won, w); ends += e
        print('%3d: %s (%d questions, %d won at most, %d turtles out)' % (k, 'same' if same else 'DIFFERENT',
                                                                         out.count(b'\x1bY3 '), w, e - 1))
        if not same:
            bad += 1
            open('/tmp/stado-failed-%d.txt' % k, 'w').write('\n'.join(script) + '\n')
    print('%d of %d the same; %d questions, %d won at most' % (n - bad, n, moves, won))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
