#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - docker.sh against the original DOCKER.SAV, run in rt11play's PDP-11 (../../stalk/tools/rt11play.py,
the 15IE-00-013 in its Latin set): the same keys to both, the screens compared after every key, the players' list
compared at the end.

A script is a player's name, the answer to "Create new player", and keys: at the menu E, H (then two keys) or
another key; in the maze the arrows (as the VT52 sent them, ESC A-D), E, and keys that only ring the bell. Keys only
docker.sh knows (HJKL, small letters at the menu) are not sent. Random scripts play the original's mazes, or
crafted ones - small mazes that random keys can finish, of other rows and widths, with boxes beside their places -
from players' lists with players at other mazes (past the last one too).

usage: compare.py [-v] --random N [--seed S]       N random scripts (the exit status is 0 when all are the same)
       compare.py [-v] --script FILE                one script, as JSON (as -v prints a failed one)
Needs pyte and the original's files (fetch.sh).
"""
import json, os, random, shutil, sys, tempfile, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, '..', '..', 'stalk', 'tools'))
from human import Terminal

SH = os.environ.get('DOCKER_SH', os.path.join(HERE, '..', 'docker.sh'))
PLAY = os.path.join(HERE, '..', '..', 'stalk', 'tools', 'rt11play.py')
ARROWS = ['\x1bA', '\x1bB', '\x1bC', '\x1bD']


def settle(t, quiet=0.15, most=4.0):
    end = time.time() + most
    t.pump(0.05)
    while time.time() < end and t.alive:
        t.pump(0.03)
        if t.quiet_for() > quiet:
            break


def ended(t):
    return os.path.exists(t.state_file + '.exit')


def same_screens(to, tb, most):
    """the two screens once both are quiet and alike, or as they are after MOST seconds (the original, emulated,
    is slower: it may be quiet for a while in the middle of its work)"""
    end = time.time() + most
    while True:
        for t in (to, tb):
            t.pump(0.03)
        so, sb = screen(to), screen(tb)
        if ended(to) and ended(tb):                             # rt11play ends with a new line at the bottom
            so, sb = so[:23], sb[1:]
        quiet = all(t.quiet_for() > 0.15 or not t.alive for t in (to, tb))
        if quiet and so == sb or time.time() > end:
            return so, sb


def screen(t):
    return [l.rstrip() for l in t.lines()]


def players(path):
    """the list as written: lines, CR and the disk's padding left out"""
    if not os.path.exists(path):
        return None
    return [l.rstrip('\r') for l in open(path, 'rb').read().replace(b'\0', b'').decode('latin1').split('\n') if l]


def run(script, verbose=False):
    """None when the same, else what differed"""
    work = tempfile.mkdtemp(prefix='docker-cmp-')
    a, b = os.path.join(work, 'orig'), os.path.join(work, 'bash')
    for d in (a, b):
        os.mkdir(d)
        for f in ('DOCKER.SAV', 'DOCKER.DAT', 'DOCKER.HLP'):
            shutil.copy(os.path.join(HERE, f), d)
        if script.get('dat'):
            open(os.path.join(d, 'DOCKER.DAT'), 'w', newline='').write(script['dat'])
        open(os.path.join(d, 'DOCKER.REC'), 'w', newline='').write(script['rec'])
    to = Terminal(['python3', '-I', PLAY, '--latin', '--baud', '0', '--ips', '0', '--dir', a,
                   os.path.join(a, 'DOCKER.SAV')], tag='docker-orig')
    tb = Terminal(['bash', SH, '-d', b, '-r', os.path.join(b, 'DOCKER.REC')], tag='docker-bash',
                  env={'HOME': work})
    why = None
    try:
        for t in (to, tb):
            settle(t, 0.3)
        keys = [script['name'] + '\r'] + script['keys']
        for n, k in enumerate(keys):
            if ended(to) and ended(tb):
                break
            for t in (to, tb):
                if not ended(t):
                    os.write(t.fd, k.encode('latin1'))
            so, sb = same_screens(to, tb, 60 if n < 2 else 15)
            if so != sb:
                diff = [i for i in range(len(so)) if so[i] != sb[i]]
                why = 'key %d %r: rows %s\n  original %r\n  bash     %r' % (n, k, diff[:4], so[diff[0]], sb[diff[0]])
                if verbose:
                    why += '\n' + '\n'.join('O|' + l for l in so) + '\n' + '\n'.join('B|' + l for l in sb)
                break
        if why is None:
            for t in (to, tb):
                t.wait_exit(3) if hasattr(t, 'wait_exit') else None
            ra, rb = players(os.path.join(a, 'DOCKER.REC')), players(os.path.join(b, 'DOCKER.REC'))
            if ra != rb:
                why = 'the players: original %r, bash %r' % (ra, rb)
    finally:
        for t in (to, tb):
            try:
                os.kill(t.pid, 9)
            except OSError:
                pass
            t.cleanup()
        shutil.rmtree(work, ignore_errors=True)
    return why


def crafted(rng):
    """a mazes file: small mazes, a box beside its place in most, on other rows and of other widths"""
    out = []
    for _ in range(rng.randint(1, 4)):
        w, h = rng.randint(4, 14), rng.randint(3, 6)
        first = rng.randint(1, 14)
        grid = [['%'] * (w + 2) for _ in range(h + 2)]
        for y in range(1, h + 1):
            for x in range(1, w + 1):
                grid[y][x] = ' ' if rng.random() < 0.85 else '%'
        free = [(x, y) for y in range(1, h + 1) for x in range(1, w + 1) if grid[y][x] == ' ']
        rng.shuffle(free)
        nbox = rng.randint(0, 2)
        for i in range(nbox):
            if len(free) < 4:
                break
            x, y = free.pop()
            grid[y][x] = '#'
            for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):          # its place beside it, if it can be
                if grid[y + dy][x + dx] == ' ' and (x + dx, y + dy) in free:
                    grid[y + dy][x + dx] = ':'
                    free.remove((x + dx, y + dy))
                    break
            else:
                gx, gy = free.pop()
                grid[gy][gx] = ':'
        if free:
            x, y = free.pop()
            grid[y][x] = 'I'
        lines = [''.join(r).rstrip() if rng.random() < 0.7 else ''.join(r) + ' ' * rng.randint(0, 3) for r in grid]
        lines = [' ' * rng.randint(0, 2) + l if i and rng.random() < 0.2 else l for i, l in enumerate(lines)]
        out.append('S%d %d\r\n' % (first, first + len(lines) - 1) + ''.join(l + '\r\n' for l in lines))
    return ''.join(out) + 'E\r\n'


def make(rng):
    script = {}
    if rng.random() < 0.5:
        script['dat'] = crafted(rng)
        mazes = script['dat'].count('S')
    else:
        mazes = 54
    others = [('QQQQQ', rng.randint(1, mazes)), ('BWW', rng.randint(0, mazes + 2)), ('E', rng.randint(1, mazes))]
    rng.shuffle(others)
    others = others[:rng.randint(0, 3)]
    script['rec'] = ''.join('%s %2d\r\n' % p for p in others) + '<\r\n'
    names = [p[0] for p in others] + ['KOS', 'Player', 'averyverylongname']
    r = rng.random()
    script['name'] = rng.choice(names) if r < 0.9 else rng.choice(['', 'TWO WORDS'])
    keys = []
    if script['name'] not in [p[0] for p in others]:
        keys.append(rng.choice(['Y\r', 'Y\r', 'Y\r', 'y\r', 'N\r', '\r']))
    inmaze = False
    for _ in range(rng.choice([10, 40, 150])):
        if not inmaze:
            k = rng.choice(['H', 'X', ' ', '1', 'F', 'G', '\x1bA', 'X', ' ', 'E' if rng.random() < 0.3 else 'X'])
            if k == 'H':
                keys += ['H', rng.choice('X 1'), rng.choice('X 1')]
                continue
            keys.append(k)
            if k == 'E':
                break
            inmaze = True
            if k == '\x1bA':
                inmaze = True                                  # ESC began the maze; A is its first key
            continue
        k = rng.choice(ARROWS * 6 + ['E', 'e', 'X', '1', '\r'])
        keys.append(k)
        if k in 'Ee':
            inmaze = False
    keys.append('E' if not inmaze else 'E')
    if inmaze:
        keys.append('E')
    script['keys'] = keys
    return script


def main():
    args = sys.argv[1:]
    verbose = '-v' in args
    seed = int(args[args.index('--seed') + 1]) if '--seed' in args else 1
    if '--script' in args:
        why = run(json.load(open(args[args.index('--script') + 1])), verbose)
        print('same' if why is None else 'DIFFERENT ' + why)
        return 0 if why is None else 1
    if '--random' not in args:
        print(__doc__)
        return 2
    rng, bad = random.Random(seed), 0
    for i in range(int(args[args.index('--random') + 1])):
        script = make(rng)
        why = run(script, verbose)
        bad += why is not None
        print('%3d %s, %s, %d keys: %s' % (i, script['name'] or '(no name)', 'crafted mazes' if script.get('dat')
                                          else 'the mazes', len(script['keys']), 'same' if why is None else
                                          'DIFFERENT ' + why))
        if why is not None and verbose:
            print(json.dumps(script))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
