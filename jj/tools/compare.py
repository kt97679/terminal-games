#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - the original JJ.SAV (jjorig.py, in rt11play's PDP-11) and jj.sh's test mode (JJ_TEST=1) on the
same scripts: their output, byte for byte, \\037 at every look at the keyboard, and jjack.dat as each left it.
rand()'s stray arguments (see jj.sh) are taken from the original's run and given to jj.sh with the script ("g"
lines); how often jj.sh's own guess at them (its real-play model) was right is counted too.

    compare.py --random N [--seed S]    N scripts of random keys
    compare.py --bot N [--seed S]       N games played by a player that reads the original's memory
    compare.py --script FILE [-v]       one script
"""
import argparse, os, random, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import jjorig

SH = os.path.join(HERE, '..', 'jj.sh')
KEYS = [55, 56, 57, 32, 32, 13, 65, 0o33]
LAST_ERR = ['']


def hof_line(rng):
    """a jjack.dat: 0-20 records, scores falling, or none"""
    if rng.random() < 0.3:
        return None
    b = bytearray(484)
    n = rng.randint(0, 20)
    score = rng.randint(50, 400)
    for i in range(1, n + 1):
        name = ''.join(rng.choice('ABCDEFGHIJKLMNOPQRSTUVWXYZ abc') for _ in range(rng.randint(1, 16)))
        r = 22 * i
        b[r:r + len(name)] = name.encode()
        b[r + 18:r + 20] = (rng.randint(0, 5)).to_bytes(2, 'little')
        b[r + 20:r + 22] = score.to_bytes(2, 'little', signed=True)
        score -= rng.randint(0, 30)
    b[18:20] = n.to_bytes(2, 'little')
    b[20:22] = (score if n else 0).to_bytes(2, 'little', signed=True)
    return 'H ' + ' '.join(str(x) for x in b)


def tail(rng):
    """the name and the question, as "k" lines: a name (or none), Return; N or another answer"""
    k = []
    for _ in range(rng.randint(0, 18)):
        k.append(rng.choice([65, 66, 67, 97, 98, 32, 49]))
    k += [13, 10] if rng.random() < 0.9 else []
    k += rng.choice([[78], [110], [13, 10], [89]])
    return ['k %d' % c for c in k]


def random_script(rng):
    lines, i = [], rng.randint(2, 300)
    lines.append('t %d %d' % (i, rng.choice([32, 13, 65])))
    end = rng.randint(3000, 30000)
    while i < end:
        i += rng.randint(1, 400)
        lines.append('t %d %d' % (i, rng.choice(KEYS)))
    h = hof_line(rng)
    return ([h] if h else []) + lines + tail(rng) + tail(rng) + ['e %d' % (end + 40000)]


class Bot:
    """at the frame's last look (main's R4 = N: every hazard moved) jumps when a gap is over Jack, and steps
    aside from a gap under him or a hazard coming; walks now and then"""
    def __init__(self, rng):
        self.rng = rng

    def __call__(self, m):
        s = lambda a: (lambda v: v - 65536 if v > 32767 else v)(m.rw(a))
        if m.looks < 3:
            return None
        if m.looks == 3:
            return 32
        jx, jfl, n = s(0o1024), s(0o1026), s(0o1042)
        if s(0o1040) > 0 or m.r[4] != n or s(0o1030) == 2:
            return None
        for i in range(1, n + 1):
            row, x, t = s(0o1174 + 2 * i), s(0o1124 + 2 * i), s(0o1314 + 2 * i)
            if t == 1 and row == jfl + 1 and x == jx and s(0o1364 + 2 * i) <= 0:
                return 32
        for i in range(1, n + 1):
            row, x, t, dx = s(0o1174 + 2 * i), s(0o1124 + 2 * i), s(0o1314 + 2 * i), s(0o1244 + 2 * i)
            if row == jfl and abs(x - jx) < 8 and s(0o1364 + 2 * i) <= 0:
                return 57 if (x < jx) == (dx > 0) and x < jx or x > jx and dx < 0 and False else (55 if x > jx else 57)
        if self.rng.random() < 0.02:
            return self.rng.choice([55, 56, 57, 56, 56])
        return None


def run_sh(script, strays):
    p = subprocess.run(['bash', SH], input=('\n'.join(script + ['g %d' % g for g in strays]) + '\n').encode(),
                       capture_output=True, env=dict(os.environ, JJ_TEST='1'), timeout=3600)
    out, hof = p.stdout, None
    if b'\x1eH' in out:                  # the table jj.sh saved, taken out of the output
        a = out.rindex(b'\x1eH')
        e = out.index(b'\n', a)
        hof = bytes(int(x) for x in out[a + 2:e].split())
        out = b''.join(out.split(out[a:e + 1]))
        while b'\x1eH' in out:
            a = out.index(b'\x1eH'); e = out.index(b'\n', a); out = out[:a] + out[e + 1:]
    return out, hof, p.stderr.decode()


def one(script, verbose=False, player=None):
    out, strays, hof, played = jjorig.run(script, full=True, player=player)
    if played:
        script = [l for l in script if not l.startswith('e ')] + played + [l for l in script if l.startswith('e ')]
    sh, shhof, err = run_sh(script, strays)
    LAST_ERR[0] = err
    h0 = None
    for l in script:
        if l.startswith('H '):
            h0 = bytes(int(x) for x in l[2:].split())
    same = out == sh and (shhof is None and hof == (h0 or b'') or shhof == hof)
    if not same and verbose:
        i = next((k for k in range(min(len(out), len(sh))) if out[k] != sh[k]), min(len(out), len(sh)))
        print('first difference at byte %d (look %d):' % (i, out[:i].count(31)))
        print('  original:', repr(out[max(0, i - 150):i + 80]))
        print('  jj.sh:   ', repr(sh[max(0, i - 150):i + 80]))
        if err:
            print(err[-2000:])
        if out == sh:
            print('  the screens the same; jjack.dat differs:', hof[:60], shhof[:60] if shhof else None)
    return same, out, strays, script


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--random', type=int)
    ap.add_argument('--bot', type=int)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--script')
    ap.add_argument('-v', action='store_true')
    a = ap.parse_args()
    if a.script:
        same, out, _, _ = one(open(a.script).read().splitlines(), True)
        print('same' if same else 'DIFFERENT')
        sys.exit(0 if same else 1)
    n = a.random or a.bot or 0
    bad = looks = levels = 0
    stray_n = [0, 0]
    for k in range(n):
        rng = random.Random(a.seed * 1000 + k)
        if a.random:
            script, player = random_script(rng), None
        else:
            end = rng.randint(20000, 60000)
            h = hof_line(rng)
            script, player = ([h] if h else []) + tail(rng) + tail(rng) + ['e %d' % end], Bot(rng)
        same, out, strays, script = one(script, a.v, player)
        st = [int(x) for x in LAST_ERR[0].split('strays: ')[1].replace(',', ' ').split() if x.isdigit()] if 'strays: ' in LAST_ERR[0] else [0, 0]
        for j in range(2): stray_n[j] += st[j]
        looks += out.count(31)
        levels += out.count(b'\x1bH\x1bJ\x1bY4 ===')   # the top floor drawn: a level's screen
        print('%3d: %s (%d looks, %d screens of a level)' % (k, 'same' if same else 'DIFFERENT', out.count(31),
                                                             out.count(b'\x1bH\x1bJ\x1bY4 ===')))
        if not same:
            bad += 1
            open('/tmp/jj-failed-%d.txt' % k, 'w').write('\n'.join(script) + '\n')
    print('%d of %d the same; %d looks, %d screens of a level' % (n - bad, n, looks, levels))
    print("rnd() calls whose number is used: %d; jj.sh's guess at the stray (real play) would give another for %d" % tuple(stray_n))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
