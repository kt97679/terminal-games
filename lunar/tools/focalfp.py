#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""focalfp.py - the floating point of FOCAL, 1969 (FLOAT.ZZM, 3-word), bit for bit, as lunar.sh does it.

A number is three 12-bit words: an exponent, and a 24-bit two's complement mantissa (the binary point after its
sign bit); here a 36-bit int, the exponent on top. The floating accumulator has a fourth word, OVER2, below the
mantissa: m below is 36 bits, H:L:O. Each pseudo-operation (FGET FADD FSUB FDIV FMUL FPOW FPUT) starts with OVER2
cleared; a stored result is the top three words. What the routines do, quirks included:

- FADD aligns the exponents (more than 23 apart: the larger number is the result), halves both, adds 36 bits,
  normalizes. A zero accumulator takes the operand as it is.
- FMUL multiplies the 24-bit magnitudes (48 bits, the top 36 kept), normalizes; then MULDIV's "ISZ OVER2" -
  were OVER2 7777 it would skip the return and run on into the divide. It never is: a product of two magnitudes
  under 1 is shifted left at least once, so OVER2 is even (kept here all the same).
- FDIV divides the magnitudes bit by bit, 23 quotient bits.
- DNORM normalizes the magnitude and puts the sign back; a mantissa of exactly 4000 0000 comes out as +0.5 at
  the next exponent (the sign is lost).
- The sign of a result is decided by the high word only (IF tests it the same way; a high word of 0 is zero).
- FITR truncates toward zero, but rounds up when the first 12 bits of the fraction are all ones.
- FSQT is Newton's method from a fixed first guess, until two guesses agree within one bit.
- input: digits (and the letters A-Z but E, as 1-26) into a 36-bit integer, normalized, then times 10 or .1
  once for each place, each a FMUL; output: scaled into 0.5..16 by FMULs, digits by multiplying by ten, rounded
  up when the next digit is 4 or more.

    python3 focalfp.py 'expression'   evaluates it with FOCAL's priorities (^ * / - +) and prints the words
"""
import sys

M12, M24, M36 = 0o7777, (1 << 24) - 1, (1 << 36) - 1
TEN = (0o0004 << 24) | (0o2400 << 12) | 0o0000
PTEN = (0o7775 << 24) | (0o3146 << 12) | 0o3147
ONE = (0o0001 << 24) | (0o2000 << 12)
SQCON1 = 0o3015


class FocalError(Exception):
    """a FOCAL error: the message is what FOCAL types, e.g. ?28.73 (it is the address of the call)"""


def s12(x):
    x &= M12
    return x - 4096 if x & 0o4000 else x


def neg36(m):
    return -m & M36


def sar36(m):
    return (m >> 1) | (m & (1 << 35))


def words(v):
    return (v >> 24) & M12, (v >> 12) & M12, v & M12


def pack(e, h, l):
    return ((e & M12) << 24) | ((h & M12) << 12) | (l & M12)


class Flac:
    """the floating accumulator and the operand registers of FLOAT.ZZM"""

    def __init__(self):
        self.e = self.m = 0                 # EXP; HORD:LORD:OVER2
        self.e1 = self.m1 = 0               # EX1; AC1H:AC1L:OVER1
        self.signf = 0
        self.remain = 0

    # -- registers
    def H(self): return self.m >> 24
    def L(self): return (self.m >> 12) & M12
    def O(self): return self.m & M12
    def H1(self): return self.m1 >> 24

    def value(self):
        return pack(self.e, self.m >> 24, self.m >> 12)

    def load(self, v):
        self.e = (v >> 24) & M12
        self.m = (v & M24) << 12

    # -- the subroutines
    def acmins(self):
        self.m = neg36(self.m)

    def minus2(self):
        self.m1 = neg36(self.m1)

    def absolv(self):
        self.signf = self.H()
        if self.signf & 0o4000:
            self.acmins()

    def resolv(self):
        if self.signf & 0o4000:
            self.acmins()

    def div2(self):
        self.m = sar36(self.m)
        self.e = (self.e + 1) & M12

    def div1(self):
        self.m1 = sar36(self.m1)
        self.e1 = (self.e1 + 1) & M12

    def mult2(self):
        self.remain = ((self.remain << 1) | (self.m >> 35)) & M12
        self.m = (self.m << 1) & M36

    def dublad(self):
        s = self.m + self.m1
        self.m = s & M36
        self.remain = (self.remain + (s >> 36)) & M12

    def test4(self):
        if self.H() == 0o4000:
            self.div2()

    def dnorm(self):
        self.absolv()
        self.test4()
        if self.m == 0:
            self.e = 0
            return
        while not (self.H() & 0o2000):
            self.mult2()
            self.e = (self.e - 1) & M12
        self.resolv()
        self.test4()

    def zero(self):
        self.e = self.m = 0

    def nox1(self):
        self.e, self.m = self.e1, self.m1

    def align(self):
        """True: aligned, add them (ALIGN's skip return)"""
        if self.H() == 0 and self.L() == 0:
            self.nox1()
            return False
        if self.m1 == 0:
            return False
        diff = (self.e - self.e1) & M12
        if diff == 0:
            return True
        amount = diff if diff & 0o4000 else -diff & M12
        if (amount + 0o27) & 0o4000:                       # more than 23 apart: the larger one
            if self.e1 & 0o4000:
                if not self.e & 0o4000:
                    return False
                if s12(diff) > 0:
                    return False
            elif not self.e & 0o4000 and s12(diff) > 0:
                return False
            self.nox1()
            return False
        if diff & 0o4000:
            for _ in range(4096 - amount):
                self.div2()
        else:
            self.e1 = (self.e1 - 1) & M12
            for _ in range(diff):
                self.div1()
        return True

    def sign(self, upd):
        """SIGN: False when the result is zero (the operation is over)"""
        self.e = (self.e + upd) & M12
        self.signf = 0 if ((self.H() & 0o4000) + self.H1()) & 0o4000 else M12
        if self.H() == 0:
            self.zero()
            return False
        if self.H() & 0o4000:
            self.acmins()
        if self.H1() == 0:
            self.zero()
            return False
        return True

    def muldiv(self):
        """False: OVER2 was 7777 - ISZ OVER2 skipped the return; the divide follows"""
        self.signf = (self.signf + 1) & M12
        if self.signf:
            self.acmins()
        self.dnorm()
        self.m = (self.m & ~M12) | ((self.m + 1) & M12)
        return self.m & M12 != 0

    def dubdiv(self):
        q = 0
        d = self.m1 >> 12
        for i in range(23):
            if i:
                self.mult2()
            s = (self.m >> 12) + d
            c = s >> 24
            if c:
                self.m = ((s & M24) << 12) | (self.m & M12)
            q = ((q << 1) | c) & M24
        self.m = (q << 12) | (self.m & M12)

    def fldv(self):
        while True:
            if self.H1() == 0:
                raise FocalError('?28.73')
            if not self.sign(-self.e1 + 1 & M12):
                return
            if not self.H1() & 0o4000:
                self.minus2()
            self.dubdiv()
            if self.muldiv():
                return

    def dmult(self):
        """False: it ran on into the divide (and that ended the operation)"""
        if not self.sign(self.e1 + 1 & M12):
            return True
        if self.H1() & 0o4000:
            self.minus2()
        p = (self.m >> 12) * (self.m1 >> 12)
        self.m = (p >> 12) & M36
        if not self.muldiv():
            self.fldv()
            return False
        self.m &= ~M12
        return True

    def fix(self):
        """FIX: the accumulator made an integer, exponent 23 (not normalized); returns LORD"""
        self.absolv()
        if s12(self.e) <= 0:
            self.e = self.m = 0
        else:
            self.m1 = (self.m1 & ~M12) | 1
            self.e1 = 0o27
            self.align()                     # either return goes on to ISZ OVER2
            if (self.O() + 1) & M12 == 0:    # the fraction's first 12 bits all ones: round up
                self.m = ((((self.m >> 12) + 1) & M24) << 12) | self.O()
            self.m &= ~M12
        self.resolv()
        return self.L()

    # -- the pseudo-operations: each starts with OVER2 and OVER1 cleared, the operand copied
    def op(self, code, v=0):
        self.m &= ~M12
        if code in 'gp':
            if code == 'g':
                self.load(v)
                return
            return self.value()
        self.e1 = (v >> 24) & M12
        self.m1 = (v & M24) << 12
        if code == '+':
            self.fadd()
        elif code == '-':
            self.minus2()
            self.fadd()
        elif code == '*':
            self.dmult()
            self.m &= ~M12
        elif code == '/':
            self.fldv()
        elif code == '^':
            self.fpow()
        self.m &= ~M12

    def fadd(self):
        if not self.align():
            return
        self.div2()
        self.div1()
        self.dublad()
        self.dnorm()

    def fnor(self):
        self.m &= ~M12
        self.dnorm()

    def fpow(self):
        if self.H() == 0:
            self.zero()
            return
        base = self.value()
        self.e, self.m = self.e1, self.m1
        n = self.fix()
        if n & 0o4000 or self.H():
            raise FocalError('?26.99')
        self.m1 &= ~M12
        self.load(ONE)
        for _ in range(n):
            self.e1 = (base >> 24) & M12
            self.m1 = (base & M24) << 12
            if not self.dmult():
                return


def run(v, *ops):
    """FINT; FGET v; the operations ('+', w), ...; FEXT: the result, 3 words packed"""
    f = Flac()
    f.load(v)
    for code, w in ops:
        f.op(code, w)
    return f.value()


def add(a, b): return run(a, ('+', b))
def sub(a, b): return run(a, ('-', b))
def mul(a, b): return run(a, ('*', b))
def div(a, b): return run(a, ('/', b))
def pow_(a, b): return run(a, ('^', b))
def neg(a): return run(0, ('-', a))


def fitr(v):
    f = Flac()
    f.load(v)
    f.fix()
    f.fnor()
    return f.value()


def fsqt(v):
    f = Flac()
    f.load(v)
    if f.H() & 0o4000:
        raise FocalError('?30.05')
    e = f.e
    it_e = ((e >> 1) | (e & 0o4000)) + (e & 1) & M12
    it = pack(it_e, SQCON1, 0)
    if f.H() == 0 and f.L() == 0:
        f.e = 0
    else:
        for _ in range(100):                # (FOCAL goes on for ever, here a number not normalized can)
            f.load(v)
            f.op('/', it)
            f.op('+', it)
            f.m &= ~M12
            f.e = (f.e - 1) & M12
            ie, ih, il = words(it)
            if f.e == ie and f.H() == ih:
                d = (il - f.L()) & M12
                if not d & 0o4000:
                    d = -d & M12
                if not (d + 1) & 0o4000:
                    break
            it = f.value()
        else:
            raise FocalError('hang')
    f.fnor()
    return f.value()


# -- input: FLINTP, DECONV, DECON, MULT10

def letter_value(c):
    """the value a character has as a digit, or None: 0-9, and A-Z but E as 1-26 (six bits of ASCII)"""
    if '0' <= c <= '9':
        return ord(c) - 48
    if 'A' <= c <= 'Z' and c != 'E':
        return ord(c) & 0o77
    return None


class Reader:
    """characters as FOCAL takes them: GETC/READC; ch is CHAR, the current character"""

    def __init__(self, text, first=None):
        self.text, self.i = text, 0
        self.ch = first

    def next(self):
        self.ch = self.text[self.i] if self.i < len(self.text) else '\r'
        self.i += 1
        return self.ch


def deconv(f, r, digits):
    """DECONV: an optional sign and spaces, then DECON; digits is [DNUMBR]"""
    f.e = f.m = 0
    digits[0] = 0
    f.signf = 0
    if r.ch == '+':
        r.next()
    elif r.ch == '-':
        f.signf = M12
        r.next()
    while r.ch == ' ':
        r.next()
    decon(f, r, digits)


def decon(f, r, digits):
    while r.ch != 'E':
        if r.ch == '.':
            return
        d = letter_value(r.ch)
        if d is None:
            return
        t = f.m * 10 + d
        f.m = t & M36
        digits[0] += 1
        if t >> 36:
            raise FocalError('?23.36')       # MULT10's remainder: the number is too long
        r.next()


def flintp(r):
    """FLINTP: the number at r.ch onwards (leading spaces skipped); returns the value, 3 words packed"""
    while r.ch == ' ':
        r.next()
    f = Flac()
    digits = [0]
    deconv(f, r, digits)
    t3 = 0
    if r.ch == '.':
        r.next()
        digits[0] = 0
        decon(f, r, digits)
        t3 = -digits[0]
    f.e = 0o43
    f.resolv()
    f.dnorm()
    f.m &= ~M12
    v = f.value()
    if r.ch == 'E':
        r.next()
        g = Flac()
        deconv(g, r, digits)
        g.resolv()
        t3 = s12(g.O() + t3)
    while t3:
        f = Flac()
        f.load(v)
        if t3 > 0:
            f.op('*', TEN)
            t3 -= 1
        else:
            f.op('*', PTEN)
            t3 += 1
        v = f.value()
    return v


def number(text):
    """a literal in a program, as FOCAL reads it"""
    r = Reader(text)
    r.next()
    return flintp(r)


# -- output: FLOUTP and TGO

def fout(v, fisw):
    """FLOUTP with the format FISW (F in bits 11-7, D in 6-0, as a line number; 0 is %): the text, without "=" """
    f = Flac()
    f.load(v)
    sign = '-' if f.H() & 0o4000 else ' '
    f.absolv()
    t3 = 0
    while True:
        e = s12(f.e)
        if e < 0:
            f.op('*', TEN)
            t3 -= 1
        elif e > 4:
            f.op('*', PTEN)
            t3 += 1
        else:
            break
    f.remain = 0
    for _ in range(e + 1):
        f.mult2()
    buf = []
    rem = f.remain
    if rem:
        if rem >= 10:
            buf.append(1)
            t3 += 1
            rem -= 10
        t3 += 1
        buf.append(rem)
    while len(buf) < 7:
        t = f.m * 10
        f.m = t & M36
        buf.append(t >> 36)
    return sign + tgo(buf, t3, fisw)


def tgo(buf, t3, fisw):
    """TGO: round the seven digits in buf (0.ddddddd times ten to t3), print them in the format"""
    scount = -7
    t1 = (fisw >> 7) & 0o37
    fcount = -t1 if t1 else -6
    decp = fisw & 0o77
    t2 = None
    if fisw == 0:
        t2 = 7
    else:
        a = fcount + decp
        if a >= 0:                          # D >= F: D = F-1
            decp = t1 - 1
            a = -1
        a += t3
        if a >= 0:
            a = 0
        a += t1
        if a < 0:                           # nothing to round (JMP FPRNT-2: ISZ T3)
            t3 += 1
        else:
            a -= 6
            if a >= 0:
                a = 0
            t2 = a + 7
    if t2 is not None:                      # round up when the next digit is 4 or more
        p = t2 - 1
        buf[p] += 1
        if buf[p] + 5 - 10 >= 0:
            cnt = -t2
            while True:
                buf[p] = 0
                cnt += 1
                if cnt == 0:
                    buf[p] += 1
                    t3 += 1
                    break
                p -= 1
                buf[p] += 1
                if buf[p] - 10 < 0:
                    break
    out = []
    k = 0
    if fisw == 0 or fcount + t3 > 0:        # FLOUT: 0.DDDDDDE+XX
        out.append('0.')
        d = buf[0]
        k = 1
        while True:
            out.append(chr(48 + d))
            fcount += 1
            if fcount == 0:
                break
            scount += 1
            if scount:
                d = buf[k]
                k += 1
            else:
                scount = -1
                d = 0
        a = abs(t3)
        out.append('E' + ('-' if t3 < 0 else '+') + (chr(48 + a // 100) if a >= 100 else '') + '%02d' % (a % 100))
        return ''.join(out)
    t1v = -t3 if fcount + t3 + decp >= 0 else fcount + decp
    while True:
        if t3 + t1v == 0:
            t3 -= 1
            scount += 1
            if scount:
                d = chr(48 + buf[k])
                k += 1
            else:
                scount = -1
                d = '0'
        elif t1v + 1 < 0:
            d = ' '
        else:
            d = '0'
        out.append(d)
        fcount += 1
        if fcount == 0:
            return ''.join(out)
        t1v += 1
        if t1v == 0:
            out.append('.')


def fmt(fspec):
    """'%6.02' -> FISW: read as a line number, group.line (the line in two digits: %6.1 is %6.10)"""
    if fspec == '%':
        return 0
    f, _, d = fspec[1:].partition('.')
    return (int(f) << 7) | (int((d + '0')[:2]) if d else 0)


if __name__ == '__main__':
    print(fout(number(sys.argv[1]), fmt(sys.argv[2] if len(sys.argv) > 2 else '%')))
