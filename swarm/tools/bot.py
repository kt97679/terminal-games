#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""bot.py - a simulated player for swarm.sh: it plays the game frame by frame through SWARM_TEST=1 (a pipe, no
terminal, no clock), reading the state after each frame and choosing its keys: away from a shot or a diver
coming down on it, else under the alien it can reach first - a diver low enough, or the formation's nearest -
firing when under it. It prints what came of each game: the waves cleared, the score, the frames it lasted.

usage: bot.py [--level N] [--seed N] [--games N] [--frames N] [--players 1|2] [--trace]
"""
import argparse
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.path.abspath(os.environ.get('SWARM_SH', os.path.join(HERE, '..', 'swarm.sh')))

ROWCOLS = [(3, 6), range(2, 8), range(1, 9), range(10), range(10)]
SLOTS = [(r, c) for r, cols in enumerate(ROWCOLS) for c in cols]     # slot: (row, column)


def parse(line):
    parts = line.split('|')
    h = parts[0].split()
    st = dict(frame=int(h[1]), mode=int(h[2]), wave=int(h[3]), nalive=int(h[4]), fx=int(h[6]), p=[])
    for q in parts[1:3]:
        v = q.split()
        st['p'].append(dict(state=int(v[1]), ships=int(v[2]), score=int(v[3]), x=int(v[4]), shot=int(v[5])))
    v = parts[3].split()[1:]
    st['divers'] = [(int(v[i]), int(v[i + 1]), int(v[i + 2]), int(v[i + 3])) for i in range(0, len(v), 4)]
    v = parts[4].split()[2:]
    st['shots'] = [(int(v[i]), int(v[i + 1])) for i in range(0, len(v), 2)]
    st['formation'] = [int(x) for x in parts[5].split()[1:]]
    return st


def choose(st, p):
    """the keys for player p: (move -1, 0, 1; fire)"""
    me = st['p'][p]
    if me['state'] != 1:
        return 0, False
    x = me['x']
    danger = []
    for bx, by in st['shots']:
        if by > 52 and abs(bx - x) < 9:
            danger.append(bx)
    for s, m, ax, ay in st['divers']:
        if m in (2, 4) and ay > 50 and abs(ax + 4 - x) < 14:
            danger.append(ax + 4)
    if danger:
        d = min(danger, key=lambda b: abs(b - x))
        move = 1 if d <= x else -1
        if (move < 0 and x < 14) or (move > 0 and x > 146):
            move = -move
        return move, False
    # the target: a diver in reach, else the nearest of the formation's lowest
    targets = [(ax + 4, ay) for s, m, ax, ay in st['divers'] if m in (2, 4) and 20 < ay < 60]
    if not targets:
        for s in st['formation']:
            r, c = SLOTS[s]
            targets.append((st['fx'] + c * 14 + 4, 6 + r * 9))
    if not targets:
        return 0, False
    tx, ty = min(targets, key=lambda t: abs(t[0] - x) - t[1] / 8)
    fire = abs(tx - x) <= 2 and me['shot'] < 0
    move = 0 if abs(tx - x) <= 1 else (1 if tx > x else -1)
    return move, fire


def play(level, seed, frames, players, trace):
    pr = subprocess.Popen(['bash', SH], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1,
                          env=dict(os.environ, SWARM_TEST='1'))
    pr.stdin.write('seed %d\nlevel %d\nplayers %d\nnew\n' % (seed, level, players))
    keys = ''
    st = None
    best_wave = 1
    for f in range(frames):
        pr.stdin.write('f 1 %s\n' % (keys or '.'))
        pr.stdin.flush()
        line = pr.stdout.readline()
        if not line:
            break
        st = parse(line)
        if trace:
            print(line.rstrip())
        best_wave = max(best_wave, st['wave'])
        if st['mode'] != 1:
            break
        keys = ''
        for p in range(players):
            m, fire = choose(st, p)
            keys += {-1: 'l', 1: 'r', 0: ''}[m] if p == 0 else {-1: 'L', 1: 'R', 0: ''}[m]
            if fire:
                keys += 'f' if p == 0 else 'F'
    pr.stdin.close()
    pr.wait()
    return dict(frames=st['frame'], over=st['mode'] == 2, waves=best_wave - 1, score=[q['score'] for q in st['p']],
                ships=[q['ships'] for q in st['p']])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--level', type=int, default=2)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--games', type=int, default=1)
    ap.add_argument('--frames', type=int, default=3000)
    ap.add_argument('--players', type=int, default=1)
    ap.add_argument('--trace', action='store_true')
    a = ap.parse_args()
    for g in range(a.games):
        r = play(a.level, a.seed + g, a.frames, a.players, a.trace)
        print('level %d seed %d: %d frames, %s, waves cleared %d, score %s, ships left %s' % (
            a.level, a.seed + g, r['frames'], 'game over' if r['over'] else 'still playing', r['waves'],
            r['score'][:a.players], r['ships'][:a.players]), flush=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
