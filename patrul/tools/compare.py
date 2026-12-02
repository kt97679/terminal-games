#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - plays the same script on the original (kosorig.py) and on patrul.sh (PATRUL_TEST=1) and
compares the screen at every loop of polling, every key waited for and the end.

usage: compare.py [--seed N] [--klass C] [--frames N] [--keys F:K,F:K...] [--random N] [-v]
  keys: F is the loop of polling, K a key: a character, or esc-A (Esc and an arrow letter), or \\ooo
"""
import os, subprocess, sys, random
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kosorig as O
import pyte

SH = os.environ.get('PATRUL_SH', os.path.join(HERE, '..', 'patrul.sh'))


def words(script):
    def esc(k):
        k = chr(k) if isinstance(k, int) else k
        return k if k.isalnum() else '\\%03o' % ord(k)
    out = []
    for it in script:
        if it[0] == 'k':
            out.append('k:' + esc(it[1]))
        elif it[0] == 's':
            out.append('s:%d:%s' % (it[1], esc(it[2])))
        else:
            out.append('f:%d:%s' % (it[1], esc(it[2])))
    return ' '.join(out)


def run_bash(script, frames):
    env = dict(os.environ, PATRUL_TEST='1', PATRUL_SCRIPT=words(script))
    if frames:
        env['PATRUL_FRAMES'] = str(frames)
    p = subprocess.run(['bash', SH, '-o'], env=env, capture_output=True, timeout=7200)
    data = p.stdout.decode('utf-8', 'replace')
    screen = pyte.Screen(80, 24)
    stream = pyte.Stream(screen)
    shots = []
    parts = data.split('\x1f')
    stream.feed(parts[0])
    for part in parts[1:]:
        shots.append((part[:1], [l.rstrip() for l in screen.display]))
        stream.feed(part[1:])
    return shots, p.stderr.decode('utf-8', 'replace')


def make_script(seed, klass, keys):
    script = [('k', 'x'), ('s', seed, str(klass))]
    for f, k in keys:
        if k.startswith('esc-'):
            script += [('f', f, '\x1b'), ('k', k[4:])]
        else:
            script.append(('f', f, k))
    return script


def compare(script, frames, verbose=False):
    orig = O.run(script, frames).shots
    mine, err = run_bash(script, frames)
    if err.strip():
        return 'patrul.sh wrote to stderr:\n' + err[-3000:]
    for i, (a, b) in enumerate(zip(orig, mine)):
        if a != b:
            out = ['shot %d: original %s, patrul.sh %s' % (i, a[0], b[0])]
            for r, (x, y) in enumerate(zip(a[1], b[1])):
                if x != y:
                    out.append('row %2d original |%s|' % (r, x))
                    out.append('       patrul.sh |%s|' % y)
            return '\n'.join(out)
    if len(orig) != len(mine):
        return 'original: %d shots, patrul.sh: %d' % (len(orig), len(mine))
    if verbose:
        print('  %d shots' % len(orig))
    return None


KEYS = list('123456789') + ['5'] * 3 + ['esc-A', 'esc-B', 'esc-C', 'esc-D'] * 3 + list('KDBOI ') + \
       ['F', 'T', 'Z', 'R', 'M', 'L'] + ['\r']


def random_keys(rnd, frames):
    keys, f = [], 1
    while True:
        f += rnd.randint(1, 12)
        if f >= frames:
            return keys
        k = rnd.choice(KEYS)
        keys.append((f, k))
        if k == 'L':
            pw = 'HOBOT' if rnd.random() < 0.7 else rnd.choice(['HOBOX', 'AAAAA', '\r'])
            for ch in pw:
                f += rnd.randint(1, 2)
                keys.append((f, ch))
        if k == 'T':
            f += rnd.randint(1, 3)
            keys.append((f, rnd.choice('123456789')))
        if k in 'FZR' and rnd.random() < 0.5:
            for _ in range(rnd.randint(1, 4)):
                f += rnd.randint(1, 30 if k == 'F' else 3)
                keys.append((f, rnd.choice(list('1234567') if k == 'F' else ['esc-A', 'esc-B', 'esc-C', 'esc-D'])))
            f += rnd.randint(1, 20)
            keys.append((f, '\r'))


def main():
    args = sys.argv[1:]
    verbose = '-v' in args
    args = [a for a in args if a != '-v']
    opt = {'--seed': '1000', '--klass': '1', '--frames': '300', '--keys': '', '--random': '0'}
    for i in range(0, len(args), 2):
        opt[args[i]] = args[i + 1]
    frames = int(opt['--frames'])
    if int(opt['--random']):
        bad = 0
        for n in range(int(opt['--random'])):
            rnd = random.Random(int(opt['--seed']) + n)
            seed, klass = rnd.randint(0, 60000), rnd.randint(1, 4)
            script = make_script(seed, klass, random_keys(rnd, frames))
            diff = compare(script, frames, verbose)
            print('%3d class %d seed %d: %s' % (n, klass, seed, 'same' if diff is None else 'DIFFERENT'), flush=True)
            if diff:
                print(diff)
                print('script:', script)
                bad += 1
        sys.exit(1 if bad else 0)
    keys = []
    for kv in filter(None, opt['--keys'].split(',')):
        f, k = kv.split(':', 1)
        keys.append((int(f), k.encode().decode('unicode_escape')))
    diff = compare(make_script(int(opt['--seed']), int(opt['--klass']), keys), frames, verbose)
    print('same' if diff is None else diff)
    sys.exit(0 if diff is None else 1)


if __name__ == '__main__':
    main()
