#!/usr/bin/env python3
"""ftest.py - f11.py, the model of SST.SAV's floating point, against the runtime itself: operands given to the
runtime's own routines in rt11play (fharness.py), the results compared bit for bit.

    python3 ftest.py [N] [SEED]      N random cases of each (default 2000): + - * /, SQRT, FLOAT, SIN, COS,
                                     ALOG, ALOG10, EXP, ATAN2, ATAN, X**Y, X**N
"""
import math, random, sys
import fharness as H, f11

N = int(sys.argv[1]) if len(sys.argv) > 1 else 2000
SEED = int(sys.argv[2]) if len(sys.argv) > 2 else 1
h = H.Harness()
FAILS = 0


def report(name, bad, n, show):
    global FAILS
    FAILS += bad
    print('%-8s %d of %d differ' % (name, bad, n))
    for s in show[:5]: print('   ', s)


def arith(rng):
    def gen():
        k = rng.random()
        a = H.randf(rng, 120, 140)
        if k < 0.3: b = H.randf(rng, 120, 140)
        elif k < 0.5:       # close exponents
            b = (a & 0x80000000) ^ (rng.getrandbits(1) << 31) | (((a >> 23) & 0xff) + rng.randint(-2, 2)) << 23 \
                | rng.getrandbits(23)
        elif k < 0.6:       # nearly equal magnitudes
            b = (a ^ (rng.getrandbits(1) << 31)) + rng.randint(-3, 3)
        elif k < 0.7:       # few bits of fraction
            b = (rng.getrandbits(1) << 31) | rng.randint(125, 135) << 23 | (rng.getrandbits(4) << 19)
        elif k < 0.8:
            a = a & 0xffff0000; b = H.randf(rng, 120, 140)
        elif k < 0.9:
            b = (rng.getrandbits(1) << 31) | rng.randint(110, 150) << 23 | 0x7fffff ^ rng.getrandbits(3)
        else:
            b = H.randf(rng, 100, 160)
        return a & 0xffffffff, b & 0xffffffff
    cases = [gen() for _ in range(N)]
    for name, op, fn in (('add', 0o63166, f11.fadd), ('sub', 0o63162, f11.fsub), ('mul', 0o62524, f11.fmul),
                         ('div', 0o60232, f11.fdiv)):
        bad, show = 0, []
        for a, b in cases:
            r = h.op2(op, a, b)
            if r is None: continue
            m = fn(a, b)
            if r != m:
                bad += 1; show.append('%08x %08x runtime %08x model %08x' % (a, b, r, m))
        report(name, bad, N, show)


def sqrt_float(rng):
    bad, show = 0, []
    for i in range(N):
        a = H.randf(rng, 100, 160) & 0x7fffffff
        if i % 4 == 0: a = H.py2f(float(rng.randint(1, 10000)))
        r, m = h.fn1(0o60016, a), f11.fsqrt(a)
        if r != m: bad += 1; show.append('%08x runtime %08x model %08x' % (a, r, m))
    report('sqrt', bad, N, show)
    bad, n = 0, 0
    for i in range(-32768, 32768, 7):
        n += 1
        if h.itof(i & 0xffff) != f11.float_(i): bad += 1
    report('float', bad, n, [])


def sincos(rng):
    def gen():
        k = rng.random()
        if k < 0.5: return H.py2f(rng.uniform(-20, 20))
        if k < 0.7: return H.py2f(rng.uniform(-1000, 1000))
        if k < 0.8: return H.py2f(rng.choice([0.0, 1.0, -1.0, math.pi, math.pi / 2, 2 * math.pi, -math.pi, 0.5, 3.0]))
        return H.randf(rng, 110, 140)
    for name, entry, fn in (('sin', 0o57476, f11.fsin), ('cos', 0o57442, f11.fcos)):
        bad, show = 0, []
        for i in range(N):
            a = gen()
            r, m = h.fn1(entry, a), fn(a)
            if r != m: bad += 1; show.append('%08x runtime %08x model %08x' % (a, r, m))
        report(name, bad, N, show)


def logexp(rng):
    def genpos():
        k = rng.random()
        if k < 0.4: return H.py2f(rng.uniform(0.001, 20))
        if k < 0.6: return H.py2f(rng.uniform(0, 1))
        if k < 0.7: return H.py2f(rng.choice([1.0, 2.0, 0.5, math.e, 10.0, 1e-5, 3.0]))
        return H.randf(rng, 100, 160) & 0x7fffffff
    def genx():
        k = rng.random()
        if k < 0.5: return H.py2f(rng.uniform(-10, 10))
        if k < 0.7: return H.py2f(rng.uniform(-80, 80))
        if k < 0.8: return H.py2f(rng.choice([0.0, 1.0, -1.0, 0.5, 2.0, 1e-9, -1e-9]))
        return H.randf(rng, 100, 134)
    for name, entry, fn, g in (('alog', 0o56532, f11.falog, genpos),
                               ('alog10', 0o56526, lambda x: f11.falog(x, True), genpos),
                               ('exp', 0o57102, f11.fexp, genx)):
        bad, show = 0, []
        for i in range(N):
            a = g()
            r, m = h.fn1(entry, a), fn(a)
            if r is None: continue
            if r != m: bad += 1; show.append('%08x runtime %08x model %08x' % (a, r, m))
        report(name, bad, N, show)


def atan_pow(rng):
    def g():
        k = rng.random()
        if k < 0.5: return H.py2f(rng.uniform(-10, 10))
        if k < 0.6: return H.py2f(rng.choice([0.0, 1.0, -1.0, 2.0, -2.0, 0.5, 1e-9, 3.0, -3.0, 1.7320508]))
        if k < 0.8: return H.py2f(rng.uniform(-0.5, 0.5))
        return H.randf(rng, 100, 150)
    bad, show = 0, []
    for i in range(N):
        y, x = g(), g()
        r, m = h.fn2(0o61072, y, x), f11.fatan2(y, x)
        if r is None: continue
        if r != m: bad += 1; show.append('%08x %08x runtime %08x model %08x' % (y, x, r, m))
    report('atan2', bad, N, show)
    bad, show = 0, []
    for i in range(N):
        x = g()
        r, m = h.fn1(0o61264, x), f11.fatan(x)
        if r != m: bad += 1; show.append('%08x runtime %08x model %08x' % (x, r, m))
    report('atan', bad, N, show)
    bad, show = 0, []
    for i in range(N):
        x = H.py2f(rng.uniform(0.01, 30)) if rng.random() < 0.8 else g()
        y = H.py2f(rng.uniform(-3, 3)) if rng.random() < 0.8 else g()
        r, m = h.op2(0o47520, x, y), f11.fpow(x, y)
        if r is None: continue
        if r != m: bad += 1; show.append('%08x %08x runtime %08x model %08x' % (x, y, r, m))
    report('x**y', bad, N, show)
    bad, show = 0, []
    for i in range(N):
        x, n = H.py2f(rng.uniform(-12, 12)), rng.randint(-12, 12)
        h.setf(H.D, x); h.w(H.D + 4, n)
        if h.run([0o47154, H.D, 0o45600, H.D + 4, 0o60520, 0o45262, H.D + 8]) is not True: continue
        r, m = h.getf(H.D + 8), f11.fpowi(x, n)
        if r != m: bad += 1; show.append('%08x %d runtime %08x model %08x' % (x, n, r, m))
    report('x**n', bad, N, show)


if __name__ == '__main__':
    for k, f in enumerate((arith, sqrt_float, sincos, logexp, atan_pow)):
        f(random.Random(SEED * 10 + k))
    print('all the same' if not FAILS else '%d differ' % FAILS)
    sys.exit(1 if FAILS else 0)
