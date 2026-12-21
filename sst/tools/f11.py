"""f11.py - SST.SAV's software floating point (RT-11 FORTRAN IV OTS, no FPU), modelled bit for bit.

A REAL is a 32-bit int, hi<<16 | lo, as the two words sit in memory: sign, 8-bit excess-128 exponent, 23 bits
of fraction (the leading 1 hidden). A hi word of 0 or 0100000 (with its fraction 0) is zero.
"""

def unpack(f):
    hi = f >> 16
    return hi >> 15, (hi >> 7) & 0xff, (f & 0x7fffff) | 0x800000

def iszero(f):
    return (f >> 16) & 0x7fff == 0

def pack(s, e, m):
    """m: 24-bit mantissa with its leading 1 at bit 23 (or 2**24 after rounding: carries into the exponent)"""
    return ((s << 31) | ((e - 1) << 23)) + m if e > 0 else 0

def fadd(a, b):
    """a + b: the OTS's 063166 (b is the top of the stack, R0R1; a below it, R2R3)"""
    if iszero(b): return a
    if iszero(a): return b
    sb, eb, mb = unpack(b)       # R0R1
    sa, ea, ma = unpack(a)       # R2R3
    d = eb - ea
    if d > 0:                    # b is the larger: it goes to R2R3
        sl, el, ml, ss, ms = sb, eb, mb, sa, ma
    else:
        sl, el, ml, ss, ms = sa, ea, ma, sb, mb
        d = -d
    # (with d == 0 the larger is a, R2R3)
    if d > 24:
        return pack(sl, el, ml)
    if d:
        rbit = (ms >> (d - 1)) & 1
        al = (ms >> d) + rbit
    else:
        rbit = 0
        al = ms
    if sl == ss:
        s = ml + al
        if s < 1 << 24:
            return pack(sl, el, s)
        el += 1
        if el > 255: return 0          # (overflow trap)
        if rbit == 0: s += 1
        return pack(sl, el, s >> 1)
    s = ml - al
    if s < 0:
        sl ^= 1
        s = -s
    if s == 0:
        return 0
    if s & 0x800000:
        return pack(sl, el, s)
    el -= 1
    s = (s << 1) | rbit
    while not s & 0x800000:
        s <<= 1
        el -= 1
    if el <= 0: return 0               # (underflow trap)
    return pack(sl, el, s)

def fneg(a):
    return a if iszero(a) else a ^ 0x80000000

def fsub(a, b):
    """a - b (063162: the top negated, then added)"""
    return fadd(a, fneg(b))

def fmul(a, b):
    """a * b: 062524 (b the top of the stack)"""
    # multiplier R0R1 = b unless a's low word is 0
    if a & 0xffff == 0:
        mr, md = a, b
    else:
        mr, md = b, a
    hi_mr = mr >> 16
    r0 = ((hi_mr << 1) | ((mr & 0xffff) >> 15)) & 0xffff
    if r0 == 0: return 0
    if ((md >> 16) << 1) & 0xffff == 0: return 0
    smr, emr, mmr = unpack(mr)
    smd, emd, mmd = unpack(md)
    es = emr + emd
    if es < 128 or es >= 384: return 0      # (underflow / overflow traps)
    e = es - 128
    t = mmd << 7
    acc = t
    frac = mmr & 0x7fffff
    for i in range(22, -1, -1):
        t >>= 1
        if frac >> i & 1:
            acc += t
    if acc < 1 << 31:
        acc <<= 1
        e -= 1
        if e <= 0: return 0
    m = (acc >> 8) + ((acc >> 7) & 1)
    return pack(smr ^ smd, e, m)

def fdiv(a, b):
    """a / b: 060232 (b, the divisor, on top)"""
    if ((b >> 16) << 1) & 0xffff == 0: return 0      # (division by zero trap)
    if ((a >> 16) << 1) & 0xffff == 0: return 0
    sa, ea, n = unpack(a)
    sb, eb, dv = unpack(b)
    d = ea - eb
    if d >= 128 or d < -128: return 0                # (overflow / underflow traps)
    s = sa ^ sb
    if n == dv:
        return pack(s, d + 129, 0x800000)
    if n > dv:
        n -= dv
        q = 1
        nbits = 23
        e = d + 129
    else:
        q = 0
        nbits = 24
        e = d + 128
    for _ in range(nbits):
        n <<= 1
        q <<= 1
        if n >= dv:
            n -= dv
            q |= 1
            if n == 0:
                pass
    if (dv >> 16) >> 1 < (n >> 16):
        q += 1
    if e <= 0: return 0
    return pack(s, e, q)

def fsqrt(x):
    """SQRT (060016), register for register"""
    hi, lo = x >> 16, x & 0xffff
    if hi == 0 or hi & 0x8000: return 0          # (a negative argument: error trap)
    r0 = (hi << 1) & 0xffff
    r2 = 0x80 | ((r0 & 0xff) >> 1)
    r3 = lo
    r0 = r0 >> 1
    if not r0 & 0x80:                             # even exponent: the mantissa doubled
        v = ((r2 << 16) | r3) << 1
        r2, r3 = (v >> 16) & 0xffff, v & 0xffff
    word = (r0 + 0x4080) & 0xffff
    rem = (r2 << 16) | r3
    q = 0
    bit = 0x800000
    while True:
        q += bit
        if q > rem:
            q -= bit
        else:
            rem = (rem - q) & 0xffffffff
            q += bit
        rem = (rem << 1) & 0xffffffff
        last = bit & 1
        bit >>= 1
        if last: break
    c = 1 if q < rem else 0
    r1 = (q & 0xffff) + c
    c = r1 >> 16
    r1 &= 0xffff
    r0 = (word & 0xff00) | ((q >> 16) & 0xff)
    # ROR R0; ROR R1; ADC R1; ADC R0
    nc = r0 & 1
    r0 = (c << 15) | (r0 >> 1)
    c = nc
    nc = r1 & 1
    r1 = (c << 15) | (r1 >> 1)
    c = nc
    r1 += c
    c = r1 >> 16
    r1 &= 0xffff
    r0 = (r0 + c) & 0xffff
    return r0 << 16 | r1

def fcmp(a, b):
    """the OTS's real compare (046374) as -1, 0, 1: what BLT / BEQ / BGT after it see"""
    if a == b: return 0
    ahi, bhi = a >> 16, b >> 16
    v = ahi | bhi
    if ahi != bhi:
        c = ahi < bhi
    else:
        c = (a & 0xffff) < (b & 0xffff)
    if not c:
        lt = v >> 15
    else:
        nv = (-v) & 0xffff
        lt = (nv >> 15) ^ (1 if v == 0x8000 else 0)
    return -1 if lt else 1

def faint(x):
    """AINT (062316): the fraction bits cleared"""
    hi = x >> 16
    r3 = (((hi << 1) & 0xff00) >> 8) - 0o230
    if r3 >= 0: return x
    if r3 <= -24: return 0
    k = -r3
    return (x >> k) << k

def float_(i):
    """FLOAT (056442) of a 16-bit integer (given as a Python int, -32768..32767)"""
    if i == 0: return 0
    s = 1 if i < 0 else 0
    m = abs(i)
    e = m.bit_length()
    return pack(s, 128 + e, m << (24 - e))

def ifix(x):
    """IFIX (062154): toward zero; |x| >= 32768 traps (0)"""
    s, e, m = unpack(x)
    if e < 128 or iszero(x): return 0
    if e >= 144: return 0                  # (integer overflow trap)
    v = m >> (152 - e)
    return -v if s else v

ONE = 0x40800000
PIO2 = 0x40c90fdb
TWOPI = 0x41c90fdb
SINC = [0x40c90fdb, 0xc0255de1, 0x3ea33458, 0xbc992663, 0x3a1ed7ba]   # C1 .. C5 (060012 down to 057772)

def _sin_body(y):
    F = 0x8000 if y >> 31 else 0
    ax = y & 0x7fffffff
    t = fdiv(ax, TWOPI)
    f = fsub(t, faint(t))
    if (f >> 16) == 0:
        return (f + (0x80000000 if F & 0x8000 else 0)) & 0xffffffff
    u = f + 0x01000000                      # INCB 1(SP): the exponent + 2
    q = faint(u)
    r = fsub(u, q)
    F |= q >> 16
    if F & 0xff:
        r ^= 0x80000000
        r = fadd(r, ONE)
    hb = (F >> 8) & 0xff
    c = hb & 1
    hb = (hb >> 1) | (hb & 0x80)
    F = (hb << 8) | (F & 0xff)
    if c:
        r ^= 0x80000000
    r2 = fmul(r, r)
    p = fmul(r2, SINC[4])
    p = fadd(SINC[3], p)
    p = fmul(r2, p)
    p = fadd(SINC[2], p)
    p = fmul(r2, p)
    p = fadd(SINC[1], p)
    p = fmul(r2, p)
    p = fadd(SINC[0], p)
    p = fmul(r, p)
    if F & 0x8000:
        p = (p + 0x80000000) & 0xffffffff
    return p

def fsin(x): return _sin_body(x)
def fcos(x): return _sin_body(fadd(x, PIO2))

LN2H = 0xbfb17218          # -ln2/2 (056540)
SQH = 0x403504f3           # sqrt(2)/2
LN2 = 0x40317218           # ln 2 (057010)
LOGE = 0x3fde5bd9          # log10(e)
ALOGQ = [0x41000000, 0x402aaada, 0x3fcca01e, 0x3f9a1955]   # Q1 .. Q4 (057076 down to 057062)

def falog(x, ten=False):
    hi = x >> 16
    if hi == 0 or hi & 0x8000: return 0          # (error trap 317)
    e = ((hi << 1) >> 8) & 0xff
    xp = (x & 0x807fffff) | (128 << 23)         # the exponent forced to 128
    d = fsub(xp, SQH)
    s = fadd(xp, SQH)
    z = fdiv(d, s)
    z2 = fmul(z, z)
    p = fmul(z2, ALOGQ[3])
    p = fadd(ALOGQ[2], p)
    p = fmul(z2, p)
    p = fadd(ALOGQ[1], p)
    p = fmul(z2, p)
    p = fadd(ALOGQ[0], p)
    p = fmul(z, p)
    p = fadd(LN2H, p)
    n = float_(e - 128)
    L = fadd(p, fmul(n, LN2))
    if ten:
        L = fmul(L, LOGE)
    return L

L2E = 0x40b8aa3b           # log2(e) (057260)
EXPK = (0xc2403d82, 0x45167379, 0x43705c5b)   # Ka, Kb, Kc

def fexp(x):
    hi = x >> 16
    if not hi & 0x8000 and hi != 0:
        if hi > 0o41660: return 0                 # (overflow trap)
    else:
        if hi > 0o141660: return 0                # (underflow trap)
    if (hi << 1) & 0xffff < 0o63000:
        return ONE
    y = fmul(x, L2E)
    n = ifix(y)
    fn = float_(n)
    r = fsub(x, fdiv(fn, L2E))
    rhi = r >> 16
    t = ((rhi << 1) & 0xffff) - 0x100
    if t <= 0:                                    # BLOS: r/4 underflows
        res = ONE
    else:
        s = (rhi & 0x8000 | (t >> 1)) << 16 | (r & 0xffff)
        Ka, Kb, Kc = EXPK
        s2 = fmul(s, s)
        t1 = fadd(Kc, s2)
        t2 = fdiv(Kb, t1)
        t3 = fadd(s, t2)
        t4 = fadd(Ka, t3)
        t5 = fdiv(s, t4)
        t6 = fadd(ONE, ((((t5 >> 16) + 0o100200) & 0xffff) << 16) | (t5 & 0xffff))   # ADD #100200: -2*t5
        res = fmul(t6, t6)
    r4 = ((n & 0xff) << 8)
    if r4 & 0x8000: r4 -= 0x10000
    r4 >>= 1
    r0 = ((res >> 16) + r4) & 0xffff
    if r0 & 0x8000: return 0                      # (overflow trap)
    return r0 << 16 | (res & 0xffff)

PI = 0x41490fdb            # 040511 007733
MPIO2 = 0xc0c90fdb         # -pi/2 (140311 007733)
TAN15 = 0x3f8930a3         # 037611 030243
PIO6 = 0x40060a92          # 040006 005222
SQ3 = 0x40ddb3d7           # 040335 131727
ATANK = [0x40800000, 0xbfaaaaa4, 0x3f4cc6db, 0xbf115d4c, 0x3ec53ac2]   # K1 .. K5 (061744 down to 061724)

def _atan_body(q, z12, z34, z5):
    if q >> 31:
        q ^= 0x80000000
        z5 += 1
    qhi = q >> 16
    big = qhi > 0o40200 or (qhi == 0o40200 and (q & 0xffff) != 0)
    # (the code: BCS on the unsigned compare of the hi words, then BGT signed; q is positive here)
    if big:
        z12 = MPIO2
        z5 -= 1
        t = fdiv(ONE, q)
    else:
        t = q
    w = 0
    if (t >> 16) > (TAN15 >> 16) or ((t >> 16) == (TAN15 >> 16) and (t & 0xffff) > (TAN15 & 0xffff)):
        w = PIO6
        d = fsub(ONE, fmul(SQ3, t))
        e = fsub(SQ3 ^ 0x80000000, t)
        t = fdiv(d, e)
    t2 = fmul(t, t)
    p = fmul(t2, ATANK[4])
    p = fadd(ATANK[3], p)
    p = fmul(t2, p)
    p = fadd(ATANK[2], p)
    p = fmul(t2, p)
    p = fadd(ATANK[1], p)
    p = fmul(t2, p)
    p = fadd(ATANK[0], p)
    a = fmul(t, p)
    b = fadd(w, a)
    b = fadd(z12, b)
    if z5 & 0xffff:
        b ^= 0x80000000
    return fadd(z34, b)

def fatan(x):
    return _atan_body(x, 0, 0, 0)

def fatan2(y, x):
    if (x >> 16) == 0:
        return PIO2 ^ (0x80000000 if y >> 31 else 0)
    ey = (((y >> 16) << 1) >> 8) & 0xff
    ex = (((x >> 16) << 1) >> 8) & 0xff
    if ey - ex > 26:
        return PIO2 ^ (0x80000000 if y >> 31 else 0)
    q = fdiv(y, x)
    z34 = 0
    if x >> 31:
        z34 = PI ^ (0x80000000 if y >> 31 else 0)
    return _atan_body(q, 0, z34, 0)

def fpowi(x, n):
    """X**N (060520), n a Python int"""
    k = abs(n)
    p = x if k & 1 else ONE
    k >>= 1
    if k == 0 and not (abs(n) & 1):
        if iszero(x): return 0                 # (0**0: error trap)
    s = x
    while k:
        s = fmul(s, s)
        bit = k & 1
        k >>= 1
        if bit:
            p = fmul(p, s)
    if n < 0:
        if (p >> 16) == 0: return 0            # (error)
        p = fdiv(ONE, p)
    return p

def fpow(x, y):
    """X**Y (047520)"""
    yhi, xhi = y >> 16, x >> 16
    if yhi & 0x8000:
        if xhi & 0x8000 or xhi == 0: return 0  # (error trap 316)
    elif yhi == 0:
        if xhi == 0: return 0                  # (error)
        return ONE
    else:
        if xhi == 0: return 0
        if xhi & 0x8000: return 0              # (error)
    return fexp(fmul(y, falog(x)))

def ipow(i, j):
    """I**J (061750) for small results"""
    if j <= 0:
        if j == 0: return 1 if i else 0
        return 1 if i == 1 else (1 if (i == -1 and j % 2 == 0) else (-1 if i == -1 else 0))
    r = 1
    for _ in range(j): r *= i
    return ((r + 0x8000) & 0xffff) - 0x8000
