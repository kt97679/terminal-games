#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""arith.py - typist.sh's arithmetic against model.py's: the SINGLE division (fint, fdiv) on random integers, the
speed and error figures of line 2185 (figures: SINGLE and NUM1$) for random and edge cases - a test of 0 seconds,
across midnight, a whole day, halfway cases - and the terminal type's VAL (val_term) for numbers and not-numbers.
typist.sh's functions are read from the script itself (all of it but its last line, main).

usage: arith.py [N]      (N random cases of each kind, by default 20000)
"""
import os, random, subprocess, sys
from fractions import Fraction
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import model

SH = os.environ.get('TYPIST_SH', os.path.join(HERE, '..', 'typist.sh'))
DRIVER = r'''
source <(sed '$d' "$1")
basic_error() { ERR=$1; }
while read -r op a b c; do
    case $op in
        q) fint $a; x=$FS y=$FM z=$FE; fint $b; fdiv $x $y $z $FS $FM $FE; echo "$FS $FM $FE" ;;
        f) figures $a $b $c; echo "$SPEED|$PERCENT" ;;
        v) ERR=''; val_term "$(printf '%b' "$a")"; echo "${ERR:-$TERM_TYPE}" ;;
    esac
done
'''


def single_parts(x):
    x = model.single(x)
    if x == 0:
        return '0 0 0'
    s, a, e = (1 if x < 0 else 0), abs(x), 0
    while a >= 2 ** 24:
        a, e = a / 2, e + 1
    while a < 2 ** 23:
        a, e = a * 2, e - 1
    return '%d %d %d' % (s, a, e)


def figures(dt, chars, errors):
    testtime = model.single(Fraction(dt) / 60)
    speed = '' if testtime == 0 else model.num1(model.single(model.single(Fraction(chars) / 5) / testtime))
    percent = '' if chars == 0 else model.num1(model.single(Fraction(100 * errors) / chars))
    return speed + '|' + percent


def val_term(s):
    try:
        v = model.val(s)
    except model.BasicError as e:
        return e.mnemonic
    return str(int(v)) if v in (1, 2, 3) else '0'


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 20000
    rng = random.Random(1982)
    cases = []
    for _ in range(n):
        a = rng.choice([rng.randint(-86399, 86399), rng.randint(1, 2000), rng.randint(-99, 99)])
        b = rng.choice([rng.randint(1, 2000), 5, 60, rng.randint(1, 16777215)])
        cases.append(('q %d %d' % (a, b), single_parts(Fraction(a, b))))
    edge = [(0, 100, 0), (1, 1, 1), (60, 300, 0), (-86399, 1300, 1300), (86399, 1, 0), (128, 1001, 3), (256, 1001, 0),
            (30, 0, 0), (-1, 77, 5), (7, 1300, 13), (59, 299, 1)]
    for chars in range(1, 1400, 7):
        for dt in (1, 2, 3, 32, 64, 128, 256, 512, 600):
            edge.append((dt, chars, chars // 9))
    for _ in range(n):
        chars = rng.randint(1, 1400)
        edge.append((rng.choice([rng.randint(-86399, 86399), rng.randint(1, 900)]), chars, rng.randint(0, chars)))
    cases += [('f %d %d %d' % e, figures(*e)) for e in edge]
    strings = ['2', '1', '3', '0', '', ' 2 ', '2.', '2.0', '+2', '02', '-2', '.2E1', '20E-1', '2E0', '1E', 'E1', '.',
               '+', 'A', '2A', '2 3', '\\t3', '1.5', '3E+0', '30E-1', '-0', '2-', 'DEC', '0.0003E4', '00000003']
    cases += [('v %s' % s.replace(' ', '\\x20'), val_term(s.replace('\\t', '\t'))) for s in strings]
    inp = ''.join(c + '\n' for c, _ in cases)
    out = subprocess.run(['bash', '-c', DRIVER, 'arith', SH], input=inp, capture_output=True, text=True)
    got = out.stdout.split('\n')
    bad = 0
    kinds = {}
    for (c, want), g in zip(cases, got):
        k = c[0]
        kinds[k] = kinds.get(k, 0) + 1
        if g != want:
            bad += 1
            if bad <= 15:
                print('DIFFERENT %-30s sh %-22r model %r' % (c, g, want))
    if len(got) - 1 != len(cases) or out.stderr:
        print('the driver: %d answers to %d cases; %s' % (len(got) - 1, len(cases), out.stderr[:500]))
        bad += 1
    print('%s: %d divisions, %d figures, %d VALs - %d different' % ('ok' if not bad else 'FAIL', kinds.get('q', 0),
                                                                  kinds.get('f', 0), kinds.get('v', 0), bad))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
