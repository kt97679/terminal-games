#!/usr/bin/env python3
"""fuzz.py - random games, the original against sst.sh (compare.py's runs): N scripts of random commands.

    fuzz.py [-n N] [-s SEED] [-l LINES]     prints the first script that differs (and saves it in fail/)
"""
import argparse, os, random, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import compare


def num(r, lo, hi, dec=1):
    v = r.uniform(lo, hi)
    return ('%.' + str(dec) + 'f') % v if r.random() < 0.6 else str(int(round(v)))


def command(r):
    c = r.choices([
        'SRSCAN', 'LRSCAN', 'PHASERS', 'PHOTONS', 'MOVE', 'SHIELDS', 'DOCK', 'DAMAGES', 'CHART', 'IMPULSE',
        'REST', 'WARP', 'STATUS', 'SENSORS', 'ORBIT', 'TRANSPORT', 'MINE', 'CRYSTALS', 'SHUTTLE', 'PLANETS',
        'REQUEST', 'REPORT', 'COMPUTER', 'COMMANDS', 'HELP', 'ABANDON', 'DESTRUCT', 'DEATHRAY', 'YES', 'NO',
        'ANSWER', 'GARBAGE'],
        [6, 5, 10, 8, 14, 5, 3, 3, 2, 3, 4, 2, 2, 2, 3, 3, 2, 1, 2, 1, 1, 1, 2, 1, 1, 0.3, 0.3, 0.5, 4, 3, 3, 1])[0]
    if c == 'PHASERS':
        k = r.random()
        if k < 0.5: return 'PHASERS %s' % num(r, 50, 1500, 0)
        if k < 0.7: return 'PHASERS'
        if k < 0.85: return 'PHASERS MANUAL %s %s %s' % (num(r, 50, 600, 0), num(r, 0, 600, 0), num(r, 0, 400, 0))
        return 'PHASERS AUTO %s' % num(r, 100, 2000, 0)
    if c == 'PHOTONS':
        n = r.randint(1, 3)
        k = r.random()
        if k < 0.6:
            return 'PHOTONS %d ' % n + ' '.join('%d %d' % (r.randint(1, 10), r.randint(1, 10)) for _ in range(n))
        if k < 0.8: return 'PHOTONS'
        return 'PHOTONS %d' % n
    if c == 'MOVE':
        k = r.random()
        if k < 0.45: return 'MOVE %s %s' % (num(r, -3, 3), num(r, -3, 3))
        if k < 0.65: return 'MOVE MANUAL %s %s' % (num(r, -10, 10), num(r, -10, 10))
        if k < 0.85: return 'MOVE AUTOMATIC %d %d' % (r.randint(1, 10), r.randint(1, 10))
        if k < 0.95: return 'MOVE A %d %d %d %d' % (r.randint(1, 8), r.randint(1, 8), r.randint(1, 10), r.randint(1, 10))
        return 'MOVE'
    if c == 'SHIELDS':
        return r.choice(['SHIELDS UP', 'SHIELDS DOWN', 'SHIELDS', 'SHIELDS TRANSFER %s' % num(r, -1000, 1500, 0),
                         'SHIELDS TRANSFER'])
    if c == 'IMPULSE':
        return r.choice(['IMPULSE %s %s' % (num(r, -2, 2), num(r, -2, 2)), 'IMPULSE A %d %d' % (r.randint(1, 10), r.randint(1, 10))])
    if c == 'REST':
        return r.choice(['REST %s' % num(r, 0.1, 3, 2), 'REST', 'REST %s' % num(r, 0.5, 10, 1)])
    if c == 'WARP':
        return 'WARP %s' % num(r, 1, 10.5)
    if c == 'COMPUTER':
        return r.choice(['COMPUTER %d %d' % (r.randint(1, 10), r.randint(1, 10)),
                         'COMPUTER %d %d %d %d' % (r.randint(1, 8), r.randint(1, 8), r.randint(1, 10), r.randint(1, 10)),
                         'COMPUTER'])
    if c == 'ANSWER':
        return r.choice(['MANUAL', 'AUTOMATIC', '1 1', '5', '%d %d' % (r.randint(-5, 10), r.randint(-5, 10)), 'Y', 'N'])
    if c == 'GARBAGE':
        return r.choice(['', 'XYZZY', '?', '3.5E2', '-.5', 'S', 'T', 'ABC DEF', '1E99'])
    return c


def script(r, nlines):
    lines = []
    t = r.random()
    if t < 0.8:
        lines += ['TOURNAMENT %d' % r.randint(1, 30000)]
    else:
        lines += ['REGULAR']
    lines += [r.choice(['SHORT', 'MEDIUM', 'LONG']), r.choice(['NOVICE', 'FAIR', 'GOOD', 'EXPERT', 'EMERITUS']),
              r.choice(['PW', 'SECRET', 'X'])]
    for _ in range(nlines):
        lines.append(command(r))
    return lines


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('-n', type=int, default=20)
    ap.add_argument('-s', type=int, default=1)
    ap.add_argument('-l', type=int, default=60)
    ap.add_argument('-t', type=int, default=65536 * 7 + 1234)
    a = ap.parse_args()
    os.makedirs(os.path.join(HERE, 'fail'), exist_ok=True)
    nd = 0
    for i in range(a.n):
        seed = a.s * 100000 + i
        r = random.Random(seed)
        lines = script(r, a.l)
        scr = ['g %d' % a.t] + compare.keys(lines)
        try:
            ok = compare.compare(scr)
        except Exception as e:
            print('seed %d: error %s' % (seed, e))
            ok = False
        if not ok:
            nd += 1
            print('seed %d DIFFERS: %r' % (seed, lines))
            with open(os.path.join(HERE, 'fail', 'seed%d.txt' % seed), 'w') as f:
                f.write('\n'.join(lines) + '\n')
            sys.stdout.flush()
        else:
            print('seed %d same' % seed); sys.stdout.flush()
    print('%d of %d differ' % (nd, a.n))


if __name__ == '__main__':
    main()
