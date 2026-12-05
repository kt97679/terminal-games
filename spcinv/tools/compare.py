#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - spcinv.sh against the original SPCINV.SAV (run by spcorig.py in rt11play's PDP-11) on the same
scripts: the clock one tick later at every reading, keys at given ticks; what each sends to the terminal must be
the same, byte for byte, with the ticks marked.

usage: compare.py [-v] --random N [--seed S] [--bot]  N random scripts (the exit status is 0 when all are the same);
                                                  with --bot bot.py plays the original, then its keys go to bash
       compare.py [-v] FILE                       one script (spcorig.py's format)
A random script: a level of expertise (now and then a wrong answer first), the clock and the highest score at
random, then ticks with keys at random - mostly Space, "," and "." - now and then Q, another key, or Esc (then
keys that do nothing, and Return to play again or Esc to quit), for 2000 to 30000 ticks; Return now and then for a
game that is over; one script in five begins with "," at every tick for a while, so that the base stays in its
hangar and the invaders come down to the barriers and the bottom.
"""
import os, random, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import spcorig, bot

SH = os.environ.get('SPCINV_SH', os.path.join(HERE, '..', 'spcinv.sh'))


def script_for(rng):
    lines = ['C %d' % rng.randrange(50 * 86400)]
    if rng.random() < 0.5:
        lines.append('P %d' % rng.choice([0, 5, 300, 1500, 5145, 65000]))
    if rng.random() < 0.15:                              # a wrong answer, asked again
        lines += ['k %d' % ord(rng.choice('XB1')), 'k 13', 'k 10'] if rng.random() < 0.5 else []
        lines += ['k %d' % ord(rng.choice('xz')), 'k 13', 'k 10']
    level = rng.choice('BIE')
    lines += ['k %d' % ord(level), 'k 13', 'k 10']
    if level == 'B':
        lines.append('k 13')
    ticks = rng.choice([2000, 6000, 15000, 30000])
    i, rate = 3, rng.choice([0.05, 0.2, 0.5])
    if rng.random() < 0.2:                               # "," every tick: the base kept in its hangar, out of
        hold = rng.randrange(3000, 25000)                # the bombs' way, the invaders come down to the bottom
        lines += ['t %d 44' % j for j in range(4, hold)]
        i, ticks = hold, hold + ticks
    while i < ticks:
        i += 1
        if i % 1500 == 0:                                # a game over by now, may be: play again
            lines.append('k 13')
        if rng.random() > rate:
            continue
        k = rng.choices([' ', ',', '.', 'Q', 'X', '\x1b'], [40, 22, 22, 2, 10, 0.5])[0]
        lines.append('t %d %d' % (i, ord(k)))
        if k == '\x1b':
            lines += ['k %d' % ord(c) for c in rng.choice(['', 'X', 'X ', ','])]
            if rng.random() < 0.8:
                lines.append('k 13')                     # play again: the clock read once more
                i += 2
            else:
                lines.append('k 27')
                break
    lines.append('e %d' % ticks)
    return '\n'.join(lines) + '\n'


def stats(out):
    """what the game went through, from what it printed"""
    import re
    ships = re.findall(rb'\x1bY#.\((...)\)', out)
    return {'games': out.count(b'Press RETURN') + (0 if out.rstrip(b'\x1f').endswith(b'quit:  ') else 0),
            'screens of invaders': out.count(b'\x1bH\x1bJ\x1bY7!'),
            'spaceships hit': len(ships), 'fast ones': sum(1 for p in ships if int(p.strip() or 0) > 200),
            'bases lost': len(re.findall(rb'\x1bY7.\x07?\x04?\*\*\*\*\*', out)),
            'invaders on the barriers': len(re.findall(rb'\x1bY[56].\x08 [/\\]-O-', out))}


def bash_run(script):
    p = subprocess.run(['bash', SH], input=script.encode(), capture_output=True,
                       env=dict(os.environ, SPCINV_TEST='1'))
    return p.stdout + (b'\nstderr: ' + p.stderr if p.stderr else b'')


def compare(script, verbose=False, player=None):
    if player:                                          # the original played first; then its keys to bash
        a, script = spcorig.run(script, player=player)
    else:
        a = spcorig.run(script)
    b = bash_run(script)
    if a == b:
        return None, a, script
    k = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
    tick = a[:k].count(0o37)
    why = 'byte %d of %d/%d, at the %dth reading of the clock' % (k, len(a), len(b), tick)
    if verbose:
        why += '\n  original %r\n  bash     %r' % (a[max(0, k - 60):k + 60], b[max(0, k - 60):k + 60])
    return why, a, script


def main():
    args = sys.argv[1:]
    verbose = '-v' in args
    if verbose:
        args.remove('-v')
    seed = 1
    if '--seed' in args:
        i = args.index('--seed')
        seed = int(args[i + 1])
        del args[i:i + 2]
    args = [a for a in args if a != "--bot"]
    if args and args[0] == "--random":
        rng, bad, total = random.Random(seed), 0, 0
        sums = {}
        for n in range(int(args[1])):
            script = script_for(rng)
            player = None
            if '--bot' in sys.argv:                     # the bot plays instead of the random keys
                script = '\n'.join(l for l in script.split('\n') if not l.startswith(('t ', 'e '))) + '\ne %d\n' % \
                    rng.choice([20000, 60000, 120000])
                script = '\n'.join(l for l in script.split('\n') if l) + '\n'
                player = bot.Player(random.Random(rng.random()), games=rng.randint(1, 3))
            why, out, script = compare(script, verbose, player)
            bad += why is not None
            total += out.count(0o37)
            for k, v in stats(out).items():
                sums[k] = sums.get(k, 0) + v
            st = stats(out)
            print('%3d %s, %d ticks, %d keys, %d screens of invaders, %d ships hit, %d bases lost: %s' % (
                n, script.split('\n')[0], out.count(0o37), script.count('\nt '), st['screens of invaders'],
                st['spaceships hit'], st['bases lost'], 'same' if why is None else 'DIFFERENT ' + why))
            if why and verbose:
                print(script)
            sys.stdout.flush()
        print('%d ticks in all; %s' % (total, ', '.join('%s %d' % kv for kv in sums.items())))
        return 1 if bad else 0
    if args:
        why, out, script = compare(open(args[0]).read(), verbose)
        print('same' if why is None else 'DIFFERENT ' + why)
        return 1 if why else 0
    print(__doc__)
    return 2


if __name__ == '__main__':
    sys.exit(main())
