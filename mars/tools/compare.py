#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - plays the same script on the original MARS (marsorig.py) and on mars.sh (MARS_TEST=1)
and compares the screen after every cycle of the game and at every prompt.

usage: compare.py [--seed N] [--mode X] [--klass C] [--frames N] [--keys F:K,...] [--random N] [-v]
"""
import os, subprocess, sys, random
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import marsorig as O
import pyte

SH = os.environ.get('MARS_SH', os.path.join(HERE, '..', 'mars.sh'))


def script_words(script):
    out = []
    for it in script:
        def esc(k):
            return k if k.isalnum() else '\\%03o' % ord(k)
        if it[0] == 'k':
            out.append('k:' + esc(it[1]))
        elif it[0] == 'l':
            out.append('l:' + it[1])
        elif it[0] == 'seed':
            out.append('s:%d:%s' % (it[1], esc(it[2])))
        else:
            out.append('f:%d:%s' % (it[1], esc(it[2])))
    return ' '.join(out)


def run_bash(script, frames=None, datfile='/dev/null'):
    env = dict(os.environ, MARS_TEST='1', MARS_SCRIPT=script_words(script), MARS_FILE=datfile,
               LC_ALL='C.UTF-8')
    if frames:
        env['MARS_FRAMES'] = str(frames)
    p = subprocess.run(['bash', SH, '-o'], env=env, capture_output=True, timeout=3600)
    data = p.stdout.decode('utf-8', 'replace')
    screen = pyte.Screen(80, 24)
    stream = pyte.Stream(screen)
    frames_, shots = [], []
    ingame = False
    parts = data.split('\x1f')
    stream.feed(parts[0])
    text = lambda: [l.rstrip() for l in screen.display]
    for i, part in enumerate(parts[1:]):
        tag, rest = part[:1], part[1:]
        last = i == len(parts) - 2
        if tag == 'F':
            if ingame and not (last and frames):
                frames_.append(text())
            elif ingame and last and frames:
                frames_.append(text())
            ingame = True
        elif tag == 'R':
            if ingame:
                shots.append(('results', text()))
            ingame = False
        elif tag == 'K' and not (last and not rest):
            shots.append(('key', text()))
        elif tag == 'L' and not (last and not rest):
            shots.append(('line', text()))
        stream.feed(rest)
    return frames_, shots, text(), p.stderr.decode()


def diff(a, b):
    for r in range(24):
        la, lb = a[r] if r < len(a) else '', b[r] if r < len(b) else ''
        if la != lb:
            return r
    return None


def compare(script, frames=None, verbose=False, quiet=False, datfile='/dev/null'):
    orig = O.run(script, frames=frames)
    bf, bs, bscreen, err = run_bash(script, frames, datfile)
    if err.strip():
        print('bash stderr:', err[:2000])
    ok = True
    n = min(len(orig.frames), len(bf))
    for i in range(n):
        r = diff(orig.frames[i], bf[i])
        if r is not None:
            ok = False
            print('frame %d differs at row %d' % (i + 1, r))
            for name, scr in (('original', orig.frames[i]), ('bash', bf[i])):
                print('---', name)
                print('\n'.join('%2d|%s' % (k, l) for k, l in enumerate(scr) if l or k == r))
            if i > 0:
                print('--- original, the cycle before')
                print('\n'.join('%2d|%s' % (k, l) for k, l in enumerate(orig.frames[i - 1]) if l))
            break
    if len(orig.frames) != len(bf):
        ok = False
        print('frames: original %d, bash %d' % (len(orig.frames), len(bf)))
    if ok:
        for i, ((w1, s1), (w2, s2)) in enumerate(zip(orig.shots, bs)):
            r = diff(s1, s2)
            if w1 != w2 or r is not None:
                ok = False
                print('shot %d: original %s, bash %s, row %s' % (i, w1, w2, r))
                print('--- original'); print('\n'.join(s1).rstrip())
                print('--- bash'); print('\n'.join(s2).rstrip())
                break
        if len(orig.shots) != len(bs):
            ok = False
            print('shots: original %s, bash %s' % ([w for w, _ in orig.shots], [w for w, _ in bs]))
    if ok and not frames:
        r = diff(orig.screen, bscreen)
        if r is not None:
            ok = False
            print('final screen differs at row %d' % r)
            print('--- original'); print('\n'.join(orig.screen).rstrip())
            print('--- bash'); print('\n'.join(bscreen).rstrip())
    if not quiet:
        print('%s: %d frames, %d shots' % ('same' if ok else 'DIFFERENT', len(orig.frames), len(orig.shots)))
    return ok


def random_script(rng, frames, mode='N', klass=None, seed=None):
    klass = str(rng.randrange(6)) if klass is None else klass
    seed = rng.randrange(1, 65536) if seed is None else seed
    s = [('k', mode), ('l', 'ABC'), ('k', 'Y'), ('seed', seed, klass)]
    f = 1
    keys = '123456789' * 3 + ' ' * 12 + 'Q\x0e'
    while f < frames:
        f += rng.randrange(1, 40)
        s.append(('f', f, rng.choice(keys)))
    return s


if __name__ == '__main__':
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument('--seed', type=int, default=1000)
    ap.add_argument('--mode', default='N')
    ap.add_argument('--klass', default='3')
    ap.add_argument('--frames', type=int, default=0)
    ap.add_argument('--keys', default='')
    ap.add_argument('--random', type=int, default=0, help='so many random scripts')
    ap.add_argument('--rseed', type=int, default=1)
    ap.add_argument('-v', action='store_true')
    a = ap.parse_args()
    if a.random:
        rng = random.Random(a.rseed)
        bad = 0
        for i in range(a.random):
            mode = rng.choice('NOKSW')
            sc = random_script(rng, a.frames or 3000, mode)
            ok = compare(sc, frames=a.frames or None, quiet=True)
            print('%3d %s class %s seed %d: %s' % (i, mode, sc[3][2], sc[3][1], 'same' if ok else 'DIFFERENT'))
            sys.stdout.flush()
            bad += not ok
            if not ok:
                break
        sys.exit(1 if bad else 0)
    script = [('k', a.mode), ('l', 'ABC'), ('k', 'Y'), ('seed', a.seed, a.klass)]
    for item in filter(None, a.keys.split(',')):
        f, k = item.split(':', 1)
        k = chr(int(k[1:], 8)) if k.startswith('\\') else k
        script.append(('f', int(f), k))
    sys.exit(0 if compare(script, frames=a.frames or None, verbose=a.v) else 1)
