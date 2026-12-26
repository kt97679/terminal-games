#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""bot.py - a simulated player for vault.sh: it plays the game frame by frame through VAULT_TEST=1 (a pipe, no
terminal, no clock). It knows the maze's rooms, not its keepers: it goes by the shortest way to the weapon, the key
and the gate (with --all to every treasure too), running, climbing, jumping over what is in the way, and strikes
at whoever stands before it, ducking under arrows.

usage: bot.py [--vault N] [--level N] [--seed N] [--games N] [--vaults N] [--safe] [--all] [--draw]
              [--keys FILE] [--trace]
  --safe     it cannot be hurt: is there a way through the vault at all?
  --vaults   go on through N vaults (1 by default)
"""
import argparse
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SH = os.path.abspath(os.environ.get('VAULT_SH', os.path.join(HERE, '..', 'vault.sh')))
Q = 16
NAMES = 'x y way vx vy hs hp lives inv at weapon bow arrows key score found treasures gopen trap'.split()


class Game:
    def __init__(self):
        self.p = subprocess.Popen(['bash', SH], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
                                  env=dict(os.environ, VAULT_TEST='1'))
        self.frames, self.log, self.draw = 0, [], False

    def tell(self, *lines):
        self.p.stdin.write(''.join(ln + '\n' for ln in lines))
        self.p.stdin.flush()

    def ask(self, line):
        self.tell(line)
        out = self.p.stdout.readline()
        if not out:
            raise RuntimeError('vault.sh ended')
        return out.rstrip('\n')

    def rooms(self):
        a = [part.split() for part in self.ask('rooms').split('|')]
        h = [int(v) for v in a[0][1:]]
        self.nx, self.ny, self.gate, self.keyat, self.gx, self.gy = h
        self.openr, self.down, self.feat, self.dist = [[int(v) for v in part] for part in a[1:]]
        return self

    def things(self):
        v = [int(x) for x in self.ask('things').split()[1:]]
        return {v[i]: (v[i + 1], v[i + 2], v[i + 3]) for i in range(0, len(v), 4) if v[i + 1]}

    def frame(self, keys=''):
        line = self.ask('f 1 ' + keys)
        self.log.append(keys)
        self.frames += 1
        if self.draw:
            self.ask('draw')
        part = line.split('|')
        h = part[0].split()
        st = dict(mode=int(h[2]), depth=int(h[3]), screen=int(h[4]))
        v = part[1].split()
        st.update({n: int(x) for n, x in zip(NAMES, v)})
        st['pose'] = v[-1]
        k = [int(x) for x in part[2].split()]
        st['keepers'] = [dict(i=k[i], kind=k[i + 1], x=k[i + 2], y=k[i + 3], way=k[i + 4], h=k[i + 5], s=k[i + 6], t=k[i + 7])
                         for i in range(0, len(k), 8)]
        a = [int(x) for x in part[3].split()]
        st['arrows'] = [tuple(a[i:i + 4]) for i in range(0, len(a), 4)]
        st['say'] = part[4].strip()
        return st


def room_of(g, x, y):
    return (y // Q - 1) // 44 * g.nx + x // Q // 32


def ladder_x(g, r):
    return (r % g.nx * 16 + (9 if r // g.nx & 1 else 3) + 2) * 2


def way(g, a, b):
    """the next room on a shortest way from a to b"""
    prev, todo = {b: None}, [b]
    for r in todo:
        near = []
        if r % g.nx < g.nx - 1 and g.openr[r]:
            near.append(r + 1)
        if r % g.nx and g.openr[r - 1]:
            near.append(r - 1)
        if g.down[r]:
            near.append(r + g.nx)
        if r >= g.nx and g.down[r - g.nx]:
            near.append(r - g.nx)
        for n in near:
            if n not in prev:
                prev[n] = r
                todo.append(n)
    return prev.get(a, -1)


REACH = {1: 13, 2: 21, 3: 21}


class Bot:
    def __init__(self, g, safe=False):
        self.g, self.safe = g, safe
        self.hold = ''

    def steer(self, st, tx, ty):
        """keys towards dot tx of the floor at ty (dots), for a player in st"""
        g = self.g
        x, y = st['x'] / Q, st['y'] / Q
        here = room_of(g, st['x'], st['y'])
        there = room_of(g, int(tx * Q), int(ty * Q))
        if st['hs'] == 2:                                    # on a ladder: on the way it was taken
            return self.hold if self.hold in ('u', 'd') else 'u'
        if st['hs'] == 1:
            return self.hold if self.hold in ('l', 'r', 'lu', 'ru') else ''
        goal = tx
        if here != there:
            n = way(g, here, there)
            if n == -1 or n is None:
                raise RuntimeError('no way from room %d to %d' % (here, there))
            if n == here + g.nx or n == here - g.nx:
                lx = ladder_x(g, here if n > here else n)
                if abs(x - lx) <= 6 and st['vx'] == 0:
                    self.hold = 'd' if n > here else 'u'
                    return self.hold
                if abs(x - lx) <= 6:
                    return ''
                goal = lx
            else:
                goal = x + (40 if n > here else -40)
        d = 1 if goal > x else -1
        if abs(goal - x) < 2:
            return ''
        key = 'r' if d > 0 else 'l'
        # what is on the floor ahead: spikes, a gap, a block
        for r in (here, here + d):
            if not 0 <= r % g.nx < g.nx or r // g.nx != here // g.nx or r < 0:
                continue
            f = g.feat[r]
            lo, hi = {1: (10, 22), 2: (12, 20), 3: (10, 22), 4: (12, 20)}.get(f, (0, 0))
            if not hi:
                continue
            edge = r % g.nx * 32 + (lo if d > 0 else hi)
            far = (edge - x) * d
            if f == 4:
                if 4 <= far <= 13 and st['y'] // Q % 44 == 0:
                    self.hold = key
                    return key + 'u'
            elif 2.5 < far <= 6.5:
                self.hold = key
                return key + 'u'
        self.hold = key
        return key

    def clear(self, a, b, y):
        """no wall between x a and b (Q) on the floor at y"""
        g = self.g
        a, b = sorted((room_of(g, a, y), room_of(g, b, y)))
        return all(g.openr[r] for r in range(a, b))

    def fight(self, st):
        """keys against a keeper close by, or None"""
        x, y = st['x'], st['y']
        if st['hs'] or st['at']:
            return '' if st['at'] and not st['hs'] else None
        for who, ax, ay, av in st['arrows']:
            if who == 2 and 0 < (x - ax) * (1 if av > 0 else -1) < 34 * Q and abs(y - ay) < 24 * Q:
                return 'd'
        near = [k for k in st['keepers'] if k['s'] < 5 and abs(k['y'] - y) < (30 if k['kind'] == 6 else 14) * Q
                and abs(k['x'] - x) < 34 * Q 
                and (k['y'] // Q - 1) // 88 * (self.g.nx // 5) + k['x'] // Q // 160 == st['screen']]   # (the others wait)
        near = [k for k in near if not (k['kind'] == 6 and k['s'] == 0) and self.clear(x, k['x'], y)]
        if not near:
            return None
        k = min(near, key=lambda k: abs(k['x'] - x))
        d = (k['x'] - x) / Q
        reach = REACH[st['weapon']] + (3 if k['kind'] == 5 else 0)
        toward = 'r' if d > 0 else 'l'
        if k['kind'] in (1, 6) and abs(d) > reach + 6:
            return None
        if abs(d) <= reach + 1:
            if (d > 0) != (st['way'] > 0) and abs(d) > 1:
                return toward
            return 'a'
        lo, hi = sorted((x // Q, k['x'] // Q))
        for r in range(room_of(self.g, lo * Q, y), room_of(self.g, hi * Q, y) + 1):      # not into a gap after it
            if self.g.feat[r] in (1, 2, 3) and lo < r % self.g.nx * 32 + 22 and hi > r % self.g.nx * 32 + 10:
                return None
        return toward if k['kind'] != 1 else ''


def play(args, seed):
    g = Game()
    g.draw = args.draw
    g.tell('seed %d' % seed, 'level %d' % args.level)
    g.p.stdin.write('new %d\n' % args.vault)
    bot = Bot(g, args.safe)
    st = g.frame()
    res = dict(seed=seed, vaults=0, frames=0, deaths=0, end='')
    for _ in range(args.vaults):
        g.rooms()
        depth, lives, began = st['depth'], st['lives'], g.frames
        want = None
        stuck = 0
        last = None
        limit = 2500 + 90 * g.nx * g.ny * (3 if args.all else 1)
        while st['depth'] == depth and st['mode'] == 1:
            if g.frames - began > limit:
                res['end'] = 'lost in vault %d, room %d, going to %s' % (depth, room_of(g, st['x'], st['y']), want)
                return res
            if args.safe and st['inv'] < 5:
                g.tell('set INV 20')
            if st['hs'] >= 3:
                st = g.frame()
                continue
            if want is None or g.frames % 15 == 0:
                th = g.things()
                here = room_of(g, st['x'], st['y'])
                first = [t for t in th.values() if t[0] in (7, 8, 9)] or [t for t in th.values() if t[0] == 6]
                if args.all:
                    rest = [t for t in th.values() if t[0] < 6 or t[0] == 10]
                    rest.sort(key=lambda t: steps(g, here, room_of(g, t[1], t[2])) * 99 + abs(t[1] - st['x']) / Q / 9)
                    first = first or rest[:1]
                want = (first[0][1] // Q, first[0][2] // Q) if first else (g.gx // Q, g.gy // Q)
            keys = bot.fight(st)
            if keys is None:
                fy = (want[1] + 43) // 44 * 44
                keys = bot.steer(st, want[0], fy)
                x, y = st['x'] // Q, st['y'] // Q
                if not keys and st['hs'] == 0 and abs(x - want[0]) < 9 and y - 40 < want[1] < y - 2:
                    keys = 'u'                                    # a thing over its head
            if args.trace:
                print(g.frames, st['x'] // Q, st['y'] // Q, st['hs'], st['hp'], 'want', want, 'keys', keys, [(k['kind'], k['x'] // Q, k['s']) for k in st['keepers'] if abs(k['x'] - st['x']) < 40 * Q and abs(k['y'] - st['y']) < 400])
            place = (st['x'], st['y'])
            stuck = stuck + 1 if place == last and not st['at'] else 0
            last = place
            if stuck > 60:                                        # against something: a jump
                keys, stuck = bot.hold[:1].replace('u', '') + 'u', 0
            st = g.frame(keys)
            if st['lives'] < lives:
                res['deaths'] += 1
                lives = st['lives']
        res['frames'] += g.frames - began
        if st['mode'] != 1:
            res['end'] = 'dead in vault %d' % depth
            break
        res['vaults'] += 1
    if args.keys:
        with open(args.keys, 'w') as f:
            f.write('\n'.join(g.log) + '\n')
    res.update(score=st['score'], hp=st['hp'])
    g.p.stdin.close()
    g.p.wait()
    return res


def steps(g, a, b):
    n = 0
    while a != b and n < 999:
        a = way(g, a, b)
        n += 1
    return n


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--vault', type=int, default=1)
    ap.add_argument('--level', type=int, default=2)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--games', type=int, default=1)
    ap.add_argument('--vaults', type=int, default=1)
    ap.add_argument('--safe', action='store_true')
    ap.add_argument('--all', action='store_true')
    ap.add_argument('--trace', action='store_true')
    ap.add_argument('--draw', action='store_true', help='have every frame drawn too (slower): no figure is missing')
    ap.add_argument('--keys', help='write the keys of the (last) game here, a line a frame, for VAULT_KEYS')
    args = ap.parse_args()
    bad = 0
    tot = dict(vaults=0, frames=0, deaths=0)
    for k in range(args.games):
        r = play(args, args.seed + k)
        for n in tot:
            tot[n] += r[n]
        bad += r['vaults'] < args.vaults
        print('seed %-5d vaults %d frames %-6d deaths %d score %-6s %s' % (r['seed'], r['vaults'], r['frames'], r['deaths'], r.get('score', '-'), r['end']), flush=True)
    print('%d games: %d vaults, %d lives lost, %.0f seconds a vault; %d games did not get through' % (
        args.games, tot['vaults'], tot['deaths'], tot['frames'] / 30 / max(1, tot['vaults']), bad))
    return 1 if args.safe and bad else 0


if __name__ == '__main__':
    sys.exit(main())
