#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - lunar.sh against the original (lunarorig.py: LUNAR in FOCAL in the emulated PDP-8), game for game.

Each game is played in the original by a pilot of its own - now a reckoning of the burn the speed and height
call for, now a guess, now an answer FOCAL must refuse (1 to 7, over 200, below 0, letters) - with a random
number generator seeded by the game's number; then lunar.sh -T game is given the same answers, and the two
printouts must be the same to the character, up to FOCAL's "*" after the game. A game ends with NO, or YES and a
second game.

    python3 lunar/tools/compare.py [--games 20] [--seed 1] [--show]
    python3 lunar/tools/compare.py --answers '0 0 170 200 ...'      one game, these answers
    python3 lunar/tools/compare.py --fixed                         the games below: the endings a pilot seldom has
"""
import argparse
import os
import random
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import lunarorig    # noqa: E402

SH = os.path.join(HERE, '..', 'lunar.sh')
FIXED = ['0 0 0 0 0 0 0 185.15 200 200 200 200 200 200 69.19 76.18 22.53 9.35 10.11 NO',      # PERFECT
         '0 0 0 0 0 0 0 179 200 200 200 200 200 156.5 185.25 15.14 17.65 8.92 9.05 NO',          # GOOD LANDING
         ' '.join(lunarorig.GAMES_1969)]
ROW = re.compile(r'^ *(\d+) +(\d+) +(\d+) +(-?) *([\d.]+) +([\d.]+) +K=:')


def coast(alt, v, mass, k, secs=10.0, dt=0.05):
    """the capsule's height and speed after secs at the rate k (miles, miles a second); None when it lands first"""
    t = 0.0
    while t < secs:
        a = 0.001 - 1.8 * k / mass
        v += a * dt
        alt -= v * dt
        mass -= k * dt
        t += dt
        if alt <= 0:
            return None, v
    return alt, v


def careful(rng, alt, v, fuel):
    """the rate that brings it nearest a safe speed for its height (or to the ground slowest)"""
    mass = 16500 + fuel
    soft = rng.uniform(0.3, 0.7) * (1.8 * 200 / mass - 0.001)
    best, cost = 0, None
    for k in [0] + list(range(8, 201)):
        if k * 10 > fuel + 0.5:
            break
        h, w = coast(alt, v, mass, k)
        c = abs(w) * 3 if h is None else abs(w - (2 * soft * h) ** 0.5)
        if cost is None or c < cost:
            best, cost = k, c
    return best


def pilot(rng, row, style):
    """an answer for the row last typed: (time, miles, feet, velocity mph, fuel)"""
    t, mi, ft, vel, fuel = row
    alt = mi + ft / 5280.0
    v = vel / 3600.0                                  # miles a second
    k = rng.random()
    if k < 0.04:
        return rng.choice(['5', '1', '7', '250', '201', '-3', '7.9', '8', '200', '200.001', 'ABC', '', '1E2',
                           '.5E3', '12.345', ' 150'])
    if style == 'random' or k < 0.1:
        return str(rng.choice([0, 0, 8, 50, 100, 150, 170, 190, 200, rng.randint(8, 200)]))
    if style == 'careful':
        kk = careful(rng, alt, v, fuel)
        return str(kk) if rng.random() < 0.7 or kk == 0 else '%.3f' % min(200, kk + rng.uniform(-0.5, 0.5))
    mass = 16500 + fuel                               # pounds
    if v <= 0 or alt <= 0:
        return '0'
    need = v * v / (2 * alt)                          # the deceleration (miles/s/s) that stops it at the ground
    amax = 1.8 * 200 / mass - 0.001
    if need < rng.uniform(0.6, 0.85) * amax and alt > 0.3:
        return '0'                                    # not yet: the later the burn, the less fuel it takes
    kk = (need + 0.001) * mass / 1.8 * (rng.uniform(0.85, 1.15) if style == 'rough' else 1.0)
    if kk < 8:
        kk = 0 if kk < 4 or alt > 1 else 8
    kk = min(200, kk)
    if style == 'fine' and kk:
        return '%.2f' % kk
    return str(int(round(kk)))


def play_original(rng, max_games=2):
    g = lunarorig.Game()
    answers = []
    games = 1
    style = rng.choice(['careful', 'careful', 'fine', 'rough', 'random'])
    while True:
        a = g.asking()
        if a == 'K':
            last = [ln for ln in lunarorig.transcript(g.out).split('\n') if ROW.match(ln)]
            m = ROW.match(last[-1]) if last else None
            if m and lunarorig.transcript(g.out).rstrip().endswith(last[-1].rstrip()):
                row = (int(m[1]), int(m[2]), int(m[3]), float(m[5]) * (-1 if m[4] else 1), float(m[6]))
                ans = pilot(rng, row, style)
            else:
                ans = str(rng.choice([0, 8, 100, 200, 5, 300]))     # after NOT POSSIBLE
        elif a == 'YN':
            if games < max_games and rng.random() < 0.7:
                ans = rng.choice(['YES', 'YES', 'N0', 'Y'])
                if ans == 'YES':
                    games += 1
                    style = rng.choice(['careful', 'fine', 'rough', 'random'])
            else:
                ans = rng.choice(['NO', 'NO', 'MAYBE'])
        else:
            break
        answers.append(ans)
        g.answer(ans)
        if len(answers) > 200:
            break
    return answers, lunarorig.transcript(g.out)


def play_sh(answers):
    r = subprocess.run(['bash', SH, '-T', 'game'], input=''.join(a + '\n' for a in answers), capture_output=True,
                       text=True, timeout=600)
    return r.stdout


def upto_star(t):
    """the printout up to the "*" FOCAL types after the game (the first is the one G was typed after)"""
    i = t.find('\n*', 2)
    return t[:i + 2] if i >= 0 else t


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--games', type=int, default=20)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--show', action='store_true')
    ap.add_argument('--answers')
    ap.add_argument('--fixed', action='store_true')
    a = ap.parse_args()
    if a.fixed:
        a.games = len(FIXED)
    bad = 0
    endings = {}
    for n in range(a.games if not a.answers else 1):
        rng = random.Random(a.seed * 100003 + n)
        if a.answers or a.fixed:
            answers = (a.answers or FIXED[n]).split()
            orig = lunarorig.play(answers)
        else:
            answers, orig = play_original(rng)
        mine = play_sh(answers)
        o, s = upto_star(orig).rstrip(), upto_star(mine).rstrip()
        for e in ('PERFECT', 'GOOD LANDING', 'CONGRATULATIONS', 'CRAFT DAMAGE', 'CRASH LANDING', 'NO SURVIVORS',
                  'FUEL OUT', 'NOT POSSIBLE', '\n?'):
            if e in o:
                endings[e] = endings.get(e, 0) + 1
        if o != s:
            bad += 1
            ol, sl = o.split('\n'), s.split('\n')
            i = next((i for i in range(max(len(ol), len(sl))) if i >= len(ol) or i >= len(sl) or ol[i] != sl[i]))
            print('game %d DIFFERS at line %d' % (n, i + 1))
            print('  answers:', ' '.join(answers))
            print('  original: %r' % (ol[i] if i < len(ol) else None))
            print('  lunar.sh: %r' % (sl[i] if i < len(sl) else None))
        elif a.show:
            print(o)
        print('game %d: %d answers, %s' % (n, len(answers), 'same' if o == s else 'DIFFERENT'), flush=True)
    print('%d games, %d different; endings seen: %s' % (a.games if not a.answers else 1, bad,
                                                         ', '.join('%s %d' % kv for kv in sorted(endings.items()))))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
