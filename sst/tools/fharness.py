"""Run SST.SAV's own threaded-code arithmetic on operands, in rt11play: the reference for the float model.

    h = Harness(); h.op2(0o62524, a, b) -> result words for  a b op  (a pushed first)
"""
import os, sys, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sstorig as O
import rt11play as R

T = 0o140000          # threaded code
D = 0o141000          # data: A at D, B at D+4, C (result) at D+10
STOPOP = 0o141400     # a native HALT the threaded code jumps to

class Halted(Exception):
    pass

class Harness:
    def __init__(self):
        self.m = O.Machine([])
        m = self.m
        # run the OTS init a little so its impure area exists: start the program until it asks for input
        try:
            for _ in range(3_000_000): m.step()
        except (O.Stop, R.Halt):
            pass
        self.sp0 = 0o137000
    def w(self, a, v): self.m.ww(a, v & 0xffff)
    def r(self, a): return self.m.rw(a)
    def run(self, code, limit=200000):
        m = self.m
        a = T
        for x in code: self.w(a, x); a += 2
        self.w(a, STOPOP)
        self.w(STOPOP, 0)            # HALT
        m.r[4] = T; m.r[6] = self.sp0; m.r[7] = 0o45572   # a JMP @(R4)+ in the OTS
        try:
            for _ in range(limit):
                if m.r[7] == STOPOP: return True
                m.step()
        except R.Halt:
            return True
        except Exception as e:
            return e
        return False
    def setf(self, a, f):   # f: 32-bit packed hi<<16|lo
        self.w(a, f >> 16); self.w(a + 2, f)
    def getf(self, a): return self.r(a) << 16 | self.r(a + 2)
    def op2(self, op, a, b):
        """push a, push b, op (stack x stack), pop -> result"""
        self.setf(D, a); self.setf(D + 4, b)
        ok = self.run([0o47154, D, 0o47154, D + 4, op, 0o45262, D + 8])
        if ok is not True: return None
        if self.m.r[6] != self.sp0: return None
        return self.getf(D + 8)
    def op1(self, op, a):
        self.setf(D, a)
        ok = self.run([0o47154, D, op, 0o45262, D + 8])
        if ok is not True: return None
        return self.getf(D + 8)
    def fn1(self, entry, a):
        """call a FUNCTION f(a) (an OTS entry), result R0R1"""
        self.setf(D, a)
        ok = self.run([0o45564, D, 0o44562, 1, entry, 0o45212, D + 8])
        if ok is not True: return None
        return self.getf(D + 8)
    def fn2(self, entry, a, b):
        self.setf(D, a); self.setf(D + 4, b)
        ok = self.run([0o45564, D + 4, 0o45564, D, 0o44562, 2, entry, 0o45212, D + 8])
        if ok is not True: return None
        return self.getf(D + 8)
    def itof(self, i):
        self.w(D, i)
        ok = self.run([0o45600, D, 0o56442, 0o45262, D + 8])
        return self.getf(D + 8) if ok is True else None
    def ftoi(self, a):
        self.setf(D, a)
        ok = self.run([0o47154, D, 0o62154, 0o45554, D + 8])
        return self.r(D + 8) if ok is True else None
    def cmp(self, a, b):
        """flags after  a b 046246 : returns -1, 0, 1 via the relational ops"""
        self.setf(D, a); self.setf(D + 4, b)
        ok = self.run([0o47154, D, 0o47154, D + 4, 0o46246, 0o45342, 0o45554, D + 8,
                       0o47154, D, 0o47154, D + 4, 0o46246, 0o45320, 0o45554, D + 10])
        lt, eq = self.r(D + 8), self.r(D + 10)
        return -1 if lt else 0 if eq else 1

def f2py(f):
    hi, lo = f >> 16, f & 0xffff
    if (hi >> 7) & 0xff == 0: return 0.0
    s = -1 if hi & 0x8000 else 1
    e = (hi >> 7) & 0xff
    m = ((hi & 0x7f) | 0x80) << 16 | lo
    return s * m / 2**24 * 2.0**(e - 128)

def py2f(x):
    """nearest F-float (round half away) of a Python float"""
    if x == 0: return 0
    import math
    s = 0x80000000 if x < 0 else 0
    x = abs(x)
    m, e = math.frexp(x)          # x = m * 2**e, 0.5 <= m < 1
    mi = int(m * 2**24 + 0.5)
    if mi == 2**24: mi >>= 1; e += 1
    E = e + 128
    if E <= 0: return 0
    if E > 255: raise OverflowError
    return s | E << 23 | (mi & 0x7fffff)

def randf(rng, emin=100, emax=156):
    s = rng.getrandbits(1) << 31
    e = rng.randint(emin, emax)
    return s | e << 23 | rng.getrandbits(23)
