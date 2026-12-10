#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""fptest.py - focalfp.py (and so lunar.sh's arithmetic) against FOCAL, 1969 itself, run in pdp8.py.

Numbers of every kind go through the real routines - FADD FSUB FMUL FDIV FPOW by a few pseudo-instructions put
in memory, FITR and FSQT through their entries, FLOUTP for the output in a set of formats, and FLINTP for numbers
typed into "S X=..." and "A X" - and through the model; every difference is printed.

    python3 lunar/tools/fptest.py [--n 3000] [--seed 1]     (needs focal69.bin: sh lunar/tools/fetch.sh)
    python3 lunar/tools/fptest.py --bash lunar/lunar.sh     the same cases through lunar.sh's own functions
"""
import argparse
import os
import random
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pdp8                 # noqa: E402
import focalfp as F         # noqa: E402

DRV = 0o5200                # FSIN's page: the functions are not used here
A, B, R, P = 0o5300, 0o5310, 0o5320, 0o5330
XINT, XSQRT, EFUN3, FLOUTP = 0o1160, 0o7400, 0o2017, 0o6000
OPS = {'+': 0o1000, '-': 0o2000, '/': 0o3000, '*': 0o4000, '^': 0o5000}


def boot():
    m = pdp8.PDP8()
    m.load_bin(open(os.path.join(HERE, 'focal69.bin'), 'rb').read())
    m.pc = 0o200
    m.run('', until='*')
    m.m[0o6002] = 0o7200                     # no "=" before numbers, as in the 1969 printouts
    return m


def poke(m, a, v):
    m.m[a], m.m[a + 1], m.m[a + 2] = F.words(v)


def peek(m, a):
    return F.pack(m.m[a], m.m[a + 1], m.m[a + 2])


def go(m, pc, stop=None, limit=3000000):
    """run from pc to a HLT (or to the address stop); None, or the error FOCAL typed"""
    m.pc, m.ion, m.ion_next = pc, False, False
    m.m[0o13] = m.m[0o35]                    # PDLXR: the push-down list from BOTTOM, as at START
    out0 = len(m.out)
    n = m.count
    try:
        while m.count - n < limit:
            if m.pc == stop:
                return None
            m.step()
            if len(m.out) > out0 and 0o77 in m.out[out0:]:
                m.run('', idle=100000)               # until all is typed, the prompt too
                t = ''.join(map(chr, m.out[out0:]))
                return t[t.index('?'):].split()[0]
    except pdp8.Halt:
        return None
    raise RuntimeError('no end: pc %o' % m.pc)


def real_op(m, a, op, b):
    poke(m, A, a)
    poke(m, B, b)
    m.m[DRV:DRV + 6] = [0o4407, 0o0300, OPS[op] | 0o0310, 0o6320, 0, 0o7402]
    err = go(m, DRV)
    return err or peek(m, R)


def real_fn(m, entry, a):
    poke(m, A, a)
    m.m[DRV:DRV + 5] = [0o4407, 0o0300, 0, 0o5730, 0]         # FINT FGET A FEXT JMP I P
    m.m[P] = entry
    try:
        err = go(m, DRV, stop=EFUN3 + 4, limit=600000)
    except RuntimeError:
        return 'hang'                        # FSQT of a number not normalized can go round for ever
    return err or F.pack(m.m[0o44], m.m[0o45], m.m[0o46])


def real_out(m, a, fisw):
    poke(m, A, a)
    m.m[P] = FLOUTP
    m.m[P + 1] = fisw
    m.m[DRV:DRV + 11] = [0o4407, 0o0300, 0, 0o1331, 0o3052, 0o4730,   # ... TAD FISWV DCA FISW JMS I P
                         0o6001, 0o1016, 0o7640, 0o5207, 0o7402]     # ION; wait for TELSW; HLT
    out0 = len(m.out)
    err = go(m, DRV)
    return err or ''.join(map(chr, m.out[out0:]))


def model_op(a, op, b):
    try:
        return F.run(a, (op, b))
    except F.FocalError as e:
        return str(e)


def model_fn(fn, a):
    try:
        return fn(a)
    except F.FocalError as e:
        return str(e)


def rnd_value(rng, erange=40):
    if rng.random() < 0.03:
        return 0
    k = rng.random()
    if k < 0.1:
        e = rng.randint(-2048, 2047)
    elif k < 0.6:
        e = rng.randint(-6, 6)
    else:
        e = rng.randint(-erange, erange)
    hl = rng.randint(1 << 22, (1 << 23) - 1)
    if rng.random() < 0.2:
        hl &= ~((1 << rng.randint(1, 22)) - 1)
        hl |= 1 << 22
    if rng.random() < 0.45:
        hl = -hl & F.M24
    return ((e & F.M12) << 24) | hl


def fmtv(v):
    return v if isinstance(v, str) else '%04o %04o %04o' % F.words(v)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--n', type=int, default=3000)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--bash', help='check lunar.sh (its fp functions) against the model instead')
    a = ap.parse_args()
    rng = random.Random(a.seed)
    if a.bash:
        return check_bash(a, rng)
    m = boot()
    bad = 0
    total = 0

    def check(what, got, want):
        nonlocal bad, total
        total += 1
        if got != want:
            bad += 1
            if bad <= 30:
                print('DIFF', what, 'focal', fmtv(got), 'model', fmtv(want))

    for i in range(a.n):
        x, y = rnd_value(rng), rnd_value(rng)
        if rng.random() < 0.3:                                    # exponents close to 23 apart
            ye = ((x >> 24) + rng.randint(-26, 26)) & F.M12
            y = (ye << 24) | (y & F.M24)
        for op in '+-*/':
            check('%s %s %s' % (fmtv(x), op, fmtv(y)), real_op(m, x, op, y), model_op(x, op, y))
        n = F.number(str(rng.randint(0, 6)))
        check('%s ^ %s' % (fmtv(x), fmtv(n)), real_op(m, x, '^', n), model_op(x, '^', n))
        check('FITR %s' % fmtv(x), real_fn(m, XINT, x), model_fn(F.fitr, x))
        sq = x if rng.random() < 0.9 else x & ~(1 << 23)
        check('FSQT %s' % fmtv(sq), real_fn(m, XSQRT, sq), model_fn(F.fsqt, sq))
        fisw = rng.choice([0, F.fmt('%3'), F.fmt('%4'), F.fmt('%6.02'), F.fmt('%6.01'), F.fmt('%7.02'),
                           F.fmt('%8.04'), rng.randint(0, 0o7777)])
        z = x if rng.random() < 0.5 else (x & F.M24) | ((rng.randint(-30, 30) & F.M12) << 24)
        check('OUT %s %04o' % (fmtv(z), fisw), real_out(m, z, fisw), model_fn(lambda v: F.fout(v, fisw), z))
        if i % 500 == 499:
            print('%d cases, %d differences' % (total, bad), flush=True)
    bad_in = check_input(m, rng, check)
    print('%d cases, %d differences' % (total, bad))
    return 1 if bad else 0


def literals(rng):
    yield from ['0', '1', '1.8', '.001', '5280', '.277777', '3600', '120', '32500', '16500', '200', '8', '.005',
                '.05', '10', '1.2', '0NO', '0YES', 'NO', 'N0', 'YES', '1E3', '2.5E-3', '-7', '-.5', '99999999999',
                '68719476735', '34359738368', '12345678901', '170', '190', '9.99', '0.0001', 'ABC', 'Z9', '1.5E+2']
    for _ in range(150):
        k = rng.random()
        if k < 0.4:
            yield str(rng.randint(0, 200))
        elif k < 0.8:
            yield '%.*f' % (rng.randint(1, 6), rng.uniform(0, 300))
        else:
            yield '%dE%d' % (rng.randint(1, 999), rng.randint(-12, 12))


def check_input(m, rng, check):
    m.pc, m.ion = 0o177, False              # START: back to FOCAL's command mode
    m.run('', until='*')
    m.pace = 2000
    before = {a for a in range(0o200, 0o7775) if peek(m, a) == F.ONE}
    m.run('S X=1\r', until='\n*')
    xa = [a for a in range(0o200, 0o7775) if peek(m, a) == F.ONE and a not in before]
    assert xa, 'X not found'
    for lit in literals(rng):
        try:
            want = F.number(lit)
        except F.FocalError as e:
            want = str(e)
        if lit[0] in '0123456789.':          # (a letter starts a variable's name; - is an operator)
            for a in xa:
                poke(m, a, 0)
            out = m.run('S X=%s\r' % lit, until='\n*', idle=3000000)
            got = [peek(m, a) for a in xa if peek(m, a)]
            got = got[0] if got else 0
            if '?' in out:
                got = out[out.index('?'):].split()[0]
            check('S X=%s' % lit, got, want)
        out = m.run('A X\r', until=':')
        for a in xa:
            poke(m, a, 0)
        out = m.run(lit + '\r', until='\n*', idle=3000000)
        got = [peek(m, a) for a in xa if peek(m, a)]
        got = got[0] if got else 0
        if '?' in out:
            got = out[out.index('?'):].split()[0]
        check('A X:%s' % lit, got, want)


def check_bash(a, rng):
    """the same kinds of cases, through lunar.sh -T fp (one per line), against the model"""
    cases, want = [], []
    for i in range(a.n):
        x, y = rnd_value(rng), rnd_value(rng)
        if rng.random() < 0.3:
            ye = ((x >> 24) + rng.randint(-26, 26)) & F.M12
            y = (ye << 24) | (y & F.M24)
        for op in '+-*/':
            cases.append('%s %d %d' % (op, x, y))
            want.append(model_op(x, op, y))
        n = F.number(str(rng.randint(0, 6)))
        cases.append('^ %d %d' % (x, n))
        want.append(model_op(x, '^', n))
        cases.append('i %d' % x)
        want.append(model_fn(F.fitr, x))
        cases.append('q %d' % x)
        want.append(model_fn(F.fsqt, x))
        fisw = rng.choice([0, F.fmt('%3'), F.fmt('%4'), F.fmt('%6.02'), F.fmt('%6.01'), F.fmt('%7.02'),
                           rng.randint(0, 0o7777)])
        cases.append('o %d %d' % (x, fisw))
        want.append(model_fn(lambda v: F.fout(v, fisw), x))
    for lit in literals(rng):
        cases.append('n %s' % lit)
        try:
            want.append(F.number(lit))
        except F.FocalError as e:
            want.append(str(e))
    r = subprocess.run(['bash', a.bash, '-T', 'fp'], input='\n'.join(cases) + '\n', capture_output=True,
                       text=True)
    got = r.stdout.split('\n')
    bad = 0
    for c, w, g in zip(cases, want, got):
        w = w if isinstance(w, str) else str(w)
        if g.strip('|') != w if c[0] != 'o' else g != '|' + w + '|':
            bad += 1
            if bad <= 30:
                print('DIFF', c, 'bash', repr(g), 'model', repr(w))
    if len(got) < len(cases):
        print('bash stopped after', len(got), 'of', len(cases), r.stderr[-500:])
        bad += 1
    print('%d cases, %d differences' % (len(cases), bad))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
