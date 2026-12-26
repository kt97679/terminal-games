#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""logic.py - the rules of vault.sh, a scene for each, played frame by frame through VAULT_TEST=1 (no terminal, no
clock; the commands are in vault.sh above test_state): the run, the jump, ladders, gaps, blocks, shelves, spikes, the
three weapons and the bow, each keeper's ways, the things, the key and the gate, lives; then many random vaults, that
each room can be reached and nothing stands where it must not; and every figure drawn, at both sizes.

usage: logic.py [-v] [WORD]       (only the scenes with WORD in their name)
"""
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from bot import NAMES  # noqa: E402

SH = os.path.abspath(os.environ.get('VAULT_SH', os.path.join(HERE, '..', 'vault.sh')))
Q = 16
FLOOR = 88          # the lower corridor's floor in dots; the upper one's is 44
results = []
ONLY = [a for a in sys.argv[1:] if not a.startswith('-')]


def play(script, size='24 80'):
    p = subprocess.run(['bash', SH], input=script, capture_output=True, text=True,
                       env=dict(os.environ, VAULT_TEST='1', VAULT_SIZE=size))
    if p.stderr:
        raise RuntimeError('shell errors: ' + p.stderr[:300])
    return p.stdout.split('\n')[:-1]


def frames(script):
    out = []
    for ln in play('seed 7\nlevel 1\nflat\n' + script):
        if not ln.startswith('F '):
            continue
        part = ln.split('|')
        h = part[0].split()
        v = part[1].split()
        st = {n: int(x) for n, x in zip(NAMES, v)}
        st.update(frame=int(h[1]), mode=int(h[2]), depth=int(h[3]), screen=int(h[4]), pose=v[-1], say=part[4].strip())
        st['x'] /= Q
        st['y'] /= Q
        k = [int(x) for x in part[2].split()]
        st['k'] = {k[i]: dict(kind=k[i + 1], x=k[i + 2] / Q, y=k[i + 3] / Q, way=k[i + 4], h=k[i + 5], s=k[i + 6]) for i in range(0, len(k), 8)}
        a = [int(x) for x in part[3].split()]
        st['left'] = st['arrows']
        st['arrows'] = [(a[i], a[i + 1] / Q, a[i + 2] / Q, a[i + 3] / Q) for i in range(0, len(a), 4)]
        out.append(st)
    return out


def scene(f):
    if ONLY and not any(w in f.__name__ for w in ONLY):
        return f
    try:
        ok = f()
        info = ''
        if isinstance(ok, tuple):
            ok, info = ok
    except Exception as e:                                  # noqa: BLE001
        ok, info = False, repr(e)[:200]
    results.append(bool(ok))
    print('%s %-18s %s %s' % ('ok  ' if ok else 'FAIL', f.__name__, f.__doc__, '' if ok and '-v' not in sys.argv else '- %s' % (info,)), flush=True)
    return f


@scene
def run():
    """a run is 2.25 dots a frame, and stops in 3 frames"""
    s = frames('at 20 88\nf 20 r\nf 5\n')
    v = [b['x'] - a['x'] for a, b in zip(s, s[1:])]
    return v[5:18] == [2.25] * 13 and s[-1]['vx'] == 0 and s[23]['vx'] == 0 and s[10]['pose'].startswith('run'), v


@scene
def jump():
    """a jump is 14 dots high and 14 frames long, 31 dots far at a run"""
    s = frames('at 20 88\nf 1 u\nf 20\n')
    top = FLOOR - min(a['y'] for a in s)
    air = sum(a['hs'] == 1 for a in s)
    r = frames('at 20 88\nf 8 r\nf 30 ru\n')
    up = [a for a in r if a['hs'] == 1]
    far = up[-1]['x'] - up[0]['x'] + 2 * 2.25            # (from the frame before to the one after)
    return 14 <= top < 15 and air in (13, 14) and 30 <= far <= 32, (top, air, far)


@scene
def walls():
    """a wall stops you, and a figure 24 high fits under a floor 40 above"""
    s = frames('way 6 0\nat 50 88\nf 20 r\n')
    return len({a['x'] for a in s[-6:]}) == 1 and 57 < s[-1]['x'] < 58, [a['x'] for a in s[-6:]]


@scene
def ladder():
    """up on a ladder takes you to the floor above, down brings you back; a side key lets go of it"""
    s = frames('ladder 1\nat 36 88\nf 45 u\nf 45 d\n')
    up, down = s[44], s[-1]
    t = frames('ladder 1\nat 42 88\nf 15 u\nf 3\nf 30 r\n')
    return up['y'] == 44 and up['hs'] == 0 and s[10]['pose'].startswith('climb') and s[10]['hs'] == 2 and down['y'] == FLOOR \
        and t[17]['hs'] == 2 and t[17]['y'] == t[15]['y'] and t[18]['hs'] == 1 and t[-1]['y'] == FLOOR and t[-1]['x'] > 60, (up, down, t[-1])


@scene
def ladder_only_near():
    """up away from a ladder is a jump; within 8 dots of its middle, a climb"""
    a = frames('ladder 1\nat 52 88\nf 2 u\n')[-1]
    b = frames('ladder 1\nat 50 88\nf 2 u\n')[-1]
    return a['hs'] == 1 and b['hs'] == 2, (a['hs'], b['hs'])


@scene
def gap():
    """a gap in the floor: run and you fall to the corridor below unharmed, jump and you are over it"""
    s = frames('feat 1 3\nat 20 44\nf 60 r\n')
    t = frames('feat 1 3\nat 20 44\nf 7 r\nf 16 ru\n')
    return s[-1]['y'] == FLOOR and s[-1]['hp'] == 6 and t[-1]['y'] == 44 and t[-1]['x'] > 55, (s[-1], t[-1])


@scene
def block():
    """a block stops a run; a jump lands on it, 8 dots up"""
    s = frames('feat 6 4\nat 20 88\nf 30 r\n')
    t = frames('feat 6 4\nat 36 88\nf 1 u\nf 6 ur\nf 12\n')
    return 38 <= s[-1]['x'] <= 41 and t[-1]['y'] == FLOOR - 8 and t[-1]['hs'] == 0, (s[-1]['x'], t[-1]['x'], t[-1]['y'])


@scene
def shelf():
    """a shelf: you pass before it, a jump lands on it, 12 dots up"""
    s = frames('feat 6 5\nat 20 88\nf 40 r\n')
    t = frames('feat 6 5\nat 48 88\nf 1 u\nf 20\n')
    return s[-1]['x'] > 100 and s[-1]['y'] == FLOOR and t[-1]['y'] == FLOOR - 12, (s[-1]['x'], t[-1]['y'])


@scene
def spikes():
    """spikes take 2 hearts and throw you back; a jump clears them; hurt, you are safe for 48 frames"""
    s = frames('feat 6 1\nat 26 88\nf 10 r\n')
    t = frames('feat 6 1\nat 20 88\nf 7 r\nf 16 ru\n')
    return s[-1]['hp'] == 4 and s[-1]['inv'] > 30 and any(a['vx'] < 0 for a in s) and t[-1]['hp'] == 6 and t[-1]['x'] > 55, (s[-1], t[-1])


@scene
def spikes_that_come():
    """spikes that come and go: 44 frames in, 12 showing their tips, 36 out, 4 going; in, you can walk over them"""
    s = frames('feat 6 2\nset TICK 0\nat 20 88\nf 96\n')
    n = [sum(a['trap'] == k for a in s) for k in range(3)]
    t = frames('feat 6 2\nset TICK 0\nat 20 88\nf 25 r\n')
    u = frames('feat 6 2\nset TICK 40\nat 48 88\nf 40\n')
    return n == [44, 16, 36] and t[-1]['hp'] == 6 and t[-1]['x'] > 60 and u[-1]['hp'] == 4, (n, t[-1]['hp'], u[-1]['hp'])


@scene
def duck():
    """down ducks: 13 dots high, under an arrow; standing, it takes a heart"""
    a = 'keeper 3 9\nat 60 88\nset INV 0\n'
    s = frames(a + 'f 140\n')
    t = frames(a + 'f 140 d\n')
    return s[-1]['hp'] < 6 and any(x['arrows'] for x in t) and t[-1]['hp'] == 6 and t[-1]['pose'] == 'crouch', (s[-1]['hp'], t[-1]['hp'])


@scene
def arrow_struck():
    """a blow at the right moment strikes an arrow out of the air"""
    s = frames('keeper 3 9\nat 60 88\nset WEAPON 2\nf 80 A\n')
    seen = [x for x in s if x['arrows']]
    return seen and s[-1]['hp'] == 6, s[-1]['hp']


@scene
def rat():
    """a rat runs its beat, bites for one heart, and dies of one blow for 20 points; a jump clears it"""
    s = frames('keeper 1 7\nat 60 88\nf 90\n')
    xs = [a['k'][0]['x'] for a in s if a['k']]
    t = frames('keeper 1 7\nat 60 88\nf 90 A\n')
    return s[-1]['hp'] < 6 and max(xs) - min(xs) > 40 and t[-1]['score'] == 20 and not t[-1]['k'], (s[-1]['hp'], t[-1]['score'])


def blows(kind, weapon, level=1):
    s = frames('level %d\nkeeper %d 7\nat 60 88\nset WEAPON %d\nset INV 9999\nf 400 A\n' % (level, kind, weapon))
    h = [a['k'].get(0, {'h': 0})['h'] for a in s]
    return [h[0]] + [b for a, b in zip(h, h[1:]) if b != a], s


@scene
def weapons():
    """fists 1, the sword 2, the axe 4: a guard (4) falls to four, two, one"""
    a, b, c = blows(2, 1)[0], blows(2, 2)[0], blows(2, 3)[0]
    return a[:5] == [4, 3, 2, 1, 0] and b[:3] == [4, 2, 0] and c[0] == 4 and c[1] <= 0, (a, b, c)


@scene
def guard():
    """a guard sees you, comes, raises his sword and takes a heart; from behind he is slower to notice; 100 points"""
    s = frames('keeper 2 8\nat 70 88\nf 120\n')
    states = {a['k'][0]['s'] for a in s if a['k']}
    x = [a['k'][0]['x'] for a in s if a['k']]
    far = frames('keeper 2 9\nat 16 88\nf 60\n')
    return s[-1]['hp'] < 6 and {1, 2, 3} <= states and x[0] - min(x) > 10 and blows(2, 2)[1][-1]['score'] >= 100 \
        and all(a['k'][0]['s'] == 0 for a in far), (states, s[-1]['hp'])


@scene
def room_to_land():
    """a keeper stays 18 dots and more from a gap or from spikes, on either side: there is room to land"""
    n = []
    for feat in (1, 2, 3):
        a = frames('feat 1 %d\nkeeper 2 3\nat 16 88\nf 700\n' % feat)
        b = frames('feat 3 %d\nkeeper 2 1\nat 16 88\nf 700\n' % feat)
        lo, hi = {2: (12, 20)}.get(feat, (10, 22))
        n += [min(x['k'][0]['x'] for x in a) - 32 - hi, 96 + lo - max(x['k'][0]['x'] for x in b)]
    return all(18 <= v < 36 for v in n), n


@scene
def guard_parries():
    """at levels 2 and 3 a guard who has seen you parries some of the blows, at level 1 none"""
    n = []
    for level in (1, 2, 3):
        out = play(''.join('flat\nseed %d\nlevel %d\nkeeper 2 7\nat 60 88\nset INV 9999\nquiet 1\nf 200 A\n' % (seed * 9999, level)
                           for seed in range(24)) + 'get PARRIED\n')
        n.append(int(out[-1].split()[1]))
    return n[0] == 0 < n[1] < n[2], n


@scene
def bones():
    """bones fall apart, get up again once, then are done with: 80 points"""
    h, s = blows(4, 2)
    st = [a['k'].get(0, {'s': -1})['s'] for a in s]
    return 6 in st and 7 in st and st.count(5) > 5 and s[-1]['score'] >= 80 and h[:2] == [4, 2] and 2 in h[2:], (h, sorted(set(st)))


@scene
def bat():
    """a bat hangs until you are within 46 dots, then swoops: a heart, unless you duck"""
    far = frames('keeper 6 9\nat 40 88\nf 60\n')
    s = frames('keeper 6 8\nat 90 88\nf 120\n')
    t = frames('keeper 6 8\nat 90 88\nf 120 d\n')
    return all(a['k'][0]['s'] == 0 for a in far) and s[-1]['hp'] < 6 and t[-1]['hp'] == 6 and any(a['k'][0]['s'] for a in t), (s[-1]['hp'], t[-1]['hp'])


@scene
def warden():
    """the warden: 14 strong, a blow of 2 hearts that yours do not stop; he drops his axe; 500 points"""
    s = frames('keeper 5 8\nat 80 88\nf 150\n')
    lost = [a['hp'] - b['hp'] for a, b in zip(s, s[1:]) if a['hp'] != b['hp']]
    h, t = blows(5, 2)
    things = play('seed 7\nlevel 1\nflat\nkeeper 5 7\nat 60 88\nset WEAPON 2\nset INV 9999\nquiet 1\nf 200 A\nthings\n')[-1]
    hurt = {a['k'][0]['s'] for a in t if a['k']}
    return lost and lost[0] == 2 and h[:3] == [14, 12, 10] and t[-1]['score'] >= 500 and 4 not in hurt and (' 9 ' in things or 'axe' in ''.join(a['say'] for a in t)), (lost, h, things)


@scene
def bow():
    """the bow: an arrow of 2 a shot, 5.5 dots a frame; none left, none shot"""
    s = frames('keeper 2 9\nat 60 88\nset BOW 1\nset ARROWS 1\nf 40 b\nf 20 b\n')
    v = [a['arrows'][0][3] for a in s if a['arrows']]
    return v and v[0] == 5.5 and s[39]['k'][0]['h'] == 2 and 'no arrows' in [a['say'] for a in s], (v[:1], s[39]['k'])


@scene
def in_the_way():
    """you do not run through a guard"""
    s = frames('keeper 2 7\nat 60 88\nset INV 9999\nf 60 r\n')
    return all(a['x'] < a['k'][0]['x'] for a in s), s[-1]['x']


@scene
def things():
    """a coin 10, a goblet 25, a gem 50, a crown 100; a potion 2 hearts; the sword, the bow with 6, the axe, 5 arrows"""
    def one(kind, before=''):
        return frames('%sthing %d 6\nat 30 88\nf 20 r\n' % (before, kind))[-1]
    worth = [one(k)['score'] for k in (1, 2, 3, 4)]
    p = one(5, 'set HP 3\n')['hp']
    sw, bo, ax = one(7), one(8), one(9)
    ar = one(10, 'set BOW 1\nset ARROWS 2\n')
    k = one(6)
    return worth == [10, 25, 50, 100] and p == 5 and sw['weapon'] == 2 and bo['bow'] == 1 and bo['left'] == 6 and ar['left'] == 7 and ax['weapon'] == 3 and k['key'] == 1 and one(5)['hp'] == 6, (worth, p, sw, bo, ax, ar, k)


@scene
def gate():
    """the gate stays shut without the key; with it, it opens and leads to the next vault, 100 points a vault"""
    a = frames('gate 7\nat 60 88\nf 60 r\n')
    b = frames('gate 7\nat 60 88\nset HASKEY 1\nf 8 r\nf 40\nf 6 r\nf 60\n')
    return a[-1]['gopen'] == 0 and a[-1]['depth'] == 1 and any('locked' in s['say'] for s in a) and any(s['hs'] == 4 for s in b) and b[-1]['depth'] == 2, (a[-1], b[-1])


@scene
def all_treasures():
    """all the treasures of a vault: 250 a vault more at its gate"""
    a = frames('gate 7\nat 60 88\nset HASKEY 1\nset GOPEN 24\nset TREASURES 3\nset FOUND 3\nf 30 r\n')[-1]
    b = frames('gate 7\nat 60 88\nset HASKEY 1\nset GOPEN 24\nset TREASURES 3\nset FOUND 2\nf 30 r\n')[-1]
    return a['score'] - b['score'] == 250 and b['score'] == 100, (a['score'], b['score'])


@scene
def lives():
    """no hearts left: you fall, and start again where you came onto the screen, 6 hearts; after three lives, the end"""
    s = frames('feat 6 1\nat 26 88\nset CKX 256\nset HP 2\nf 9 r\nf 70\n')
    t = frames('feat 6 1\nat 26 88\nset HP 2\nset LIVES 1\nf 9 r\nf 70\n')
    return any(a['hs'] == 3 and a['pose'].startswith('die') for a in s) and s[-1]['lives'] == 2 and s[-1]['hp'] == 6 and s[-1]['x'] == 16 and t[-1]['mode'] == 2, (s[-1], t[-1]['mode'])


@scene
def same_luck():
    """the same seed and the same keys: the same game"""
    sc = 'seed 99\nlevel 2\nnew 2\nf 60 r\nf 20 rA\nf 30 l\nf 10 u\nrooms\nthings\n'
    return play(sc) == play(sc) != play(sc.replace('99', '98'))


@scene
def every_figure():
    """every pose of every figure is drawn, at both sizes, and four times the dots at the larger"""
    a = [ln.split() for ln in play('figures\n')]
    b = [ln.split() for ln in play('figures\n', '48 160')]
    n = [int(x[3]) for x in a[:-1]]
    m = [int(x[3]) for x in b[:-1]]
    r = sum(m) / sum(n)
    return len(n) == len(m) > 400 and min(n) >= 8 and 3.4 < r < 4.4, (len(n), min(n), r)


@scene
def corners():
    """the four corners of every screen are stone, at both sizes"""
    bad = []
    for size in ('24 80', '48 160'):
        for ln in play(''.join('seed %d\nnew %d\ncorners\n' % (s, 1 + s % 5) for s in range(12)), size):
            if ln.startswith('C') and any(c != '1111' for c in ln.split()[1:-1]):
                bad.append(ln)
    return not bad, bad[:3]


@scene
def random_vaults():
    """200 random vaults: all rooms joined; the key, the gate and the entrance apart; no gap over a gap or a ladder"""
    script = ''.join('seed %d\nnew %d\nrooms\nthings\nmap\n' % (s, 1 + s % 6) for s in range(200))
    out = play(script)
    i = n = 0
    rooms = 0
    while i < len(out):
        a = [p.split() for p in out[i].split('|')]
        nx, ny, gate, key, gx, gy = [int(v) for v in a[0][1:]]
        openr, down, feat, dist = [[int(v) for v in p] for p in a[1:]]
        th = [int(v) for v in out[i + 1].split()[1:]]
        h = ny * 11 + 1
        tiles = out[i + 2:i + 2 + h]
        i += 2 + h
        n += 1
        rooms += nx * ny
        seen, todo = {0}, [0]
        for r in todo:
            for q in ([r + 1] if openr[r] else []) + ([r - 1] if r % nx and openr[r - 1] else []) + ([r + nx] if down[r] else []) + \
                    ([r - nx] if r >= nx and down[r - nx] else []):
                if q not in seen:
                    seen.add(q)
                    todo.append(q)
        bad = []
        if len(seen) != nx * ny:
            bad.append('rooms apart')
        if len({0, gate, key}) != 3:
            bad.append('the key or the gate at the entrance')
        if any(openr[r] for r in range(nx - 1, nx * ny, nx)) or any(down[nx * (ny - 1):]):
            bad.append('a way out')
        for r, f in enumerate(feat):
            if f and (down[r] or r >= nx and down[r - nx] or r in (0, gate, key)):
                bad.append('something in room %d' % r)
            if f == 3 and (r + nx >= nx * ny or feat[r + nx] or down[r + nx]):
                bad.append('a gap over something, room %d' % r)
        kinds = [th[j + 1] for j in range(0, len(th), 4)]
        if kinds.count(6) != 1:
            bad.append('%d keys' % kinds.count(6))
        for j in range(0, len(th), 4):                       # each thing is in open space
            c, r = th[j + 2] // 32, (th[j + 3] - 1) // 64
            if th[j + 1] and tiles[r][c] not in '08':
                bad.append('a thing in a wall, tile %d %d' % (r, c))
        if len(tiles) != h or any(len(t) != nx * 16 for t in tiles):
            bad.append('the map')
        if bad:
            return False, (n - 1, bad)
    return n == 200, (n, rooms)


print('%d scenes, %d failed' % (len(results), results.count(False)))
sys.exit(0 if all(results) else 1)
