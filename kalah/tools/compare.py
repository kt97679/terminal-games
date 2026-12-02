#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - plays the same lines on the original KALAH (kalahorig.py) and on kalah.sh (KALAH_TEST=1)
and compares the screen at every line the program waits for, before every move and at every game's end.

usage: compare.py [-v] [--games N] LINE...      the lines typed (answers, depths, moves)
       compare.py [-v] --random N [--seed S] [--depth D] [--games G]
                       N random sessions of G games (1 by default): who plays each side, the depths
                       (up to D, 3 by default), who goes first, and moves typed by a person, some
                       of them wrong; the session ends when its lines do.
"""
import os, subprocess, sys, random
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kalahorig as O
import pyte

SH = os.environ.get('KALAH_SH', os.path.join(HERE, '..', 'kalah.sh'))
KINDS = {'L': 'line', 'M': 'move', 'E': 'end'}


def run_bash(lines, games=None):
    env = dict(os.environ, KALAH_TEST='1', KALAH_SCRIPT='\n'.join(lines))
    if games:
        env['KALAH_GAMES'] = str(games)
    p = subprocess.run(['bash', SH, '-o'], env=env, capture_output=True, timeout=36000)
    data = p.stdout.decode('utf-8', 'replace')
    screen = pyte.Screen(80, 24)
    stream = pyte.Stream(screen)
    shots = []
    parts = data.split('\x1f')
    stream.feed(parts[0])
    for part in parts[1:]:
        shots.append((KINDS.get(part[:1], part[:1]), [l.rstrip() for l in screen.display]))
        stream.feed(part[1:])
    return shots, p.stderr.decode('utf-8', 'replace')


def compare(lines, games=None, verbose=False):
    """-> None if the same, else a description of the first difference"""
    orig = [(k, s) for k, s, n in O.run(lines, games).shots]
    mine, err = run_bash(lines, games)
    if err.strip():
        return 'kalah.sh wrote to stderr:\n' + err[-2000:]
    for i, (a, b) in enumerate(zip(orig, mine)):
        if a != b:
            out = ['shot %d: original %s, kalah.sh %s' % (i, a[0], b[0])]
            for r, (x, y) in enumerate(zip(a[1], b[1])):
                if x != y:
                    out.append('row %2d original |%s|' % (r + 1, x))
                    out.append('       kalah.sh |%s|' % y)
            return '\n'.join(out)
    if len(orig) != len(mine):
        return 'original: %d shots, kalah.sh: %d; the last of the longer: %s' % (
            len(orig), len(mine), (orig if len(orig) > len(mine) else mine)[min(len(orig), len(mine))][0])
    if verbose:
        print('  %d shots, %d moves' % (len(orig), sum(k == 'move' for k, s in orig)))
    return None


def random_lines(rnd, depth, games):
    lines = []
    for g in range(games):
        for side in range(2):
            if rnd.random() < 0.1:
                lines.append(rnd.choice(['', 'x', ' Ч', '1']))      # a wrong answer, asked again
            if rnd.random() < 0.6:
                lines += [rnd.choice('МMm'), str(rnd.randint(1, depth))]
                if rnd.random() < 0.1:
                    lines[-1] = rnd.choice(['0', '-2', '99', 'x', ''])  # out of range: 1 or 10 (not 99 here)
                    if lines[-1] == '99':
                        lines[-1] = '0'
            else:
                lines.append(rnd.choice('Ч^~'))
        lines.append(rnd.choice('AaАBbБ'))
        for _ in range(rnd.randint(20, 120)):                    # moves of a person, wrong ones too
            r = rnd.random()
            lines.append(str(rnd.randint(1, 6)) if r < 0.85 else rnd.choice(['0', '7', 'x', '', '-1', '3 4', ' 5',
                                                                              '+2', '65537', '12x', '-']))
    return lines


def main():
    args = sys.argv[1:]
    verbose = '-v' in args
    args = [a for a in args if a != '-v']
    opt = {}
    for name in ('--random', '--seed', '--depth', '--games'):
        if name in args:
            i = args.index(name)
            opt[name] = int(args[i + 1])
            del args[i:i + 2]
    games = opt.get('--games')
    if '--random' in opt:
        bad = 0
        for n in range(opt['--random']):
            seed = opt.get('--seed', 1) + n
            lines = random_lines(random.Random(seed), opt.get('--depth', 3), games or 1)
            diff = compare(lines, games or 1, verbose)
            print('%3d seed %d: %s' % (n, seed, 'same' if diff is None else 'DIFFERENT'), flush=True)
            if diff:
                print(diff)
                print('lines:', lines)
                bad += 1
        sys.exit(1 if bad else 0)
    diff = compare(args, games, verbose)
    print('same' if diff is None else diff)
    sys.exit(0 if diff is None else 1)


if __name__ == '__main__':
    main()
