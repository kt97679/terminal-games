"""Decompile the threaded code of SST.SAV's FORTRAN routines into readable pseudo-FORTRAN.

python3 decomp.py SEG [ROUTINE...]     SEG = root, ov1 .. ov9, or all
"""
import os, sys, struct
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import routines as R

R50 = R.R50
def f2py(hi, lo):
    if (hi >> 7) & 0xff == 0: return 0.0
    s = -1 if hi & 0x8000 else 1
    e = (hi >> 7) & 0xff
    m = ((hi & 0x7f) | 0x80) << 16 | lo
    return s * m / 2**24 * 2.0**(e - 128)
HEX = True
def fmtfh(hi, lo):
    t = fmtf(f2py(hi, lo))
    return t + (':%04x%04x' % (hi, lo) if HEX else '')
def fmtf(x):
    r = repr(x)
    for p in range(1, 9):
        t = '%.*g' % (p, x)
        if abs(float(t) - x) <= abs(x) * 2**-23: return t + ('.' if '.' not in t and 'e' not in t else '')
    return r

# ---- operand kinds: k literal word, v variable address, f formal slot, t target
# each op: (operands, handler-name, extra)
OPS = {}
def op(addr, kinds, h, *extra): OPS[addr] = (kinds, h, extra)
# pushes
op(0o45564, 'k', 'push_k')
op(0o45600, 'v', 'push', 'i')
op(0o44636, 'f', 'push', 'i')
op(0o45232, 'k', 'push_rk')
op(0o47154, 'k', 'push_r')
op(0o47166, 'f', 'push', 'r')
op(0o45356, 'k', 'push_d')
op(0o45376, 'f', 'push', 'd')
op(0o47332, 'k', 'push_b')
op(0o45550, '', 'dup', 'i')
op(0o47142, '', 'dup', 'r')
op(0o45204, '', 'pushres', 'r')
op(0o47726, '', 'pushres', 'i')
# stores
op(0o45554, 'v', 'store', 'i')
op(0o44614, 'f', 'store', 'i')
op(0o45262, 'k', 'store_a', 'r')
op(0o45716, 'v', 'storekeep', 'i')
op(0o45722, 'k', 'storekeep_a', 'r')
op(0o45734, 'k', 'storekeep_a', 'd')
op(0o45246, '', 'store_ind_below', 'r')
op(0o45560, '', 'store_ind', 'i')
op(0o47326, '', 'store_ind', 'b')
op(0o47322, 'v', 'storeb_v')
op(0o45574, 'k', 'store_ind_k', 'i')
op(0o45610, 'v', 'store_ind_v', 'i')
op(0o47346, 'v', 'store_ind_v', 'b')
op(0o44652, 'f', 'store_ind_v', 'i')
op(0o45624, '', 'store_ind_c', '0')
op(0o45644, '', 'store_ind_c', '1')
op(0o45306, '', 'store_ind_c', '0.0')
op(0o45570, 'kv', 'assign_kv', 'i')
op(0o47414, 'kv', 'assign_kv', 'b')
op(0o47430, 'kf', 'assign_kv', 'b')
op(0o45604, 'vv', 'assign_vv', 'i')
op(0o44626, 'vf', 'assign_vv_rev', 'i')   # MOV (R4)+,R0; MOV @(R4)+,R1; MOV (R0),(R1): formal = var
op(0o44644, 'fv', 'assign_vv', 'i')
op(0o45620, 'v', 'assign_c', '0')
op(0o45636, 'v', 'assign_c', '1')
op(0o44666, 'f', 'assign_c', '1')
op(0o45276, 'k', 'assign_ca', '0.0')
op(0o47212, 'kk', 'assign_aa', 'r')
op(0o47260, 'kf', 'assign_aa', 'd')
op(0o47172, 'kk', 'assign_rk')
op(0o47224, 'k', 'store_ind_a', 'r')
op(0o47240, 'fk', 'assign_aa', 'r')
op(0o45212, 'k', 'storeres_a', 'r')
op(0o47732, 'v', 'storeres', 'i')
op(0o45222, '', 'storeres_ind', 'r')
op(0o46004, '', 'popres', 'r')
# integer arithmetic
op(0o46662, '', 'bin', '+', 'i')
op(0o46676, 'k', 'bin_k', '+')
op(0o46712, 'v', 'bin_v', '+', 'i')
op(0o44722, 'f', 'bin_v', '+', 'i')
op(0o46706, 'kv', 'upd_k', '+')
op(0o46722, 'vv', 'upd_v', '+')
op(0o46726, '', 'bin', '-', 'i')
op(0o46742, 'k', 'bin_k', '-')
op(0o46756, 'v', 'bin_v', '-', 'i')
op(0o46766, 'vv', 'upd_v', '-')
op(0o46772, '', 'bin_c', '+', '1')
op(0o46776, 'v', 'upd_c', '+', '1')
op(0o47010, '', 'bin_c', '-', '1')
op(0o47014, 'v', 'upd_c', '-', '1')
op(0o45012, '', 'neg', 'i')
op(0o45016, 'v', 'negv', 'i')
op(0o44516, '', 'neg', 'r')
op(0o44530, 'k', 'negv', 'r')
op(0o45416, '', 'bin', '.OR.', 'i')
op(0o45422, '', 'bin', '.AND.', 'i')
op(0o47440, '', 'un', '.NOT.', 'i')
op(0o61004, 'v', 'bin_v', '*', 'i')
op(0o61010, 'k', 'bin_k', '*')
op(0o61012, '', 'bin', '*', 'i')
op(0o63672, 'k', 'bin_k', '/')
op(0o45030, '', 'cmp_ss')
op(0o47036, '', 'rtst')
op(0o47026, '', 'tst')
op(0o47042, 'v', 'tst_v')
op(0o47052, 'f', 'tst_v')
op(0o45446, '', 'tst')
op(0o45452, 'v', 'tstb_v')
# real arithmetic
op(0o56442, '', 'conv', 'FLOAT', 'r')
op(0o46210, '', 'conv', 'FLOAT', 'r')
op(0o62154, '', 'conv', 'IFIX', 'i')
op(0o62316, '', 'conv', 'AINT?', 'r')
op(0o63626, '', 'conv', 'SNGL', 'r')
op(0o62510, 'k', 'bin_a', '*')
op(0o62520, 'k', 'bin_rk', '*')
op(0o62524, '', 'bin', '*', 'r')
op(0o63116, 'k', 'bin_rk', '+')
op(0o63146, 'k', 'bin_a', '+')
op(0o63166, '', 'bin', '+', 'r')
op(0o63162, '', 'bin', '-', 'r')
op(0o60216, 'k', 'bin_a', '/')
op(0o60226, 'k', 'bin_rk', '/')
op(0o60232, '', 'bin', '/', 'r')
# compares
op(0o45034, 'k', 'cmp_k')
op(0o45040, 'v', 'cmp_v')
op(0o45060, 'v', 'cmp_vrev')
op(0o45064, 'vk', 'cmp_vk')
op(0o45070, 'vv', 'cmp_vv')
op(0o47062, 'f', 'cmp_v')
op(0o47112, 'fk', 'cmp_vk')
op(0o47120, 'fv', 'cmp_vv')
op(0o46224, 'k', 'rcmp_arev')
op(0o46246, '', 'rcmp')
op(0o46260, 'fk', 'rcmp_ak')     # formal real vs short literal
op(0o46264, 'kk', 'rcmp_ak')
op(0o46300, 'k', 'rcmp_k')
op(0o46346, 'kk', 'rcmp_aa')
op(0o46362, 'k', 'rcmp_a')
op(0o46610, 'kk', 'dcmp_aa')
# relational -> logical
for a, r in ((0o45316, '.LE.'), (0o45320, '.EQ.'), (0o45326, '.GT.'), (0o45330, '.GE.'), (0o45340, '.NE.'), (0o45342, '.LT.')):
    op(a, '', 'rel', r)
# branches (taken when the condition holds)
for a, r in ((0o45112, 'LE'), (0o45114, 'EQ'), (0o45122, 'GT'), (0o45124, 'GE'), (0o45132, 'NE'), (0o45134, 'LT')):
    op(a, 't', 'br', r)
op(0o45126, 't', 'goto')
op(0o45104, 'vkt', 'doend_k')
op(0o45074, 'vvt', 'doend_v')
op(0o45140, 'kft', 'doend_f')
op(0o45654, 'v', 'agoto')
op(0o45660, '', 'cgoto')
op(0o47126, 'ttt', 'aif')
# calls / returns
op(0o44562, 'nk', 'call')
op(0o44554, 'nv', 'calli')
op(0o47676, '', 'ret')
op(0o47674, 'v', 'retv', 'i')
op(0o47666, 'k', 'retv', 'r')
op(0o62260, '', 'nop')
# array addressing


# real add/sub in place to a named variable (dest last operand)
op(0o63026, 'kk', 'rupd_lit', '+')
op(0o63066, 'kk', 'rupd_lit', '-')
op(0o63034, 'fk', 'rupd_v', '+')
op(0o63040, 'fk', 'rupd_v', '-')
op(0o63044, 'kk', 'rupd_v', '-')
op(0o63056, 'kk', 'rupd_v', '+')
op(0o63076, 'k', 'rupd_pop', '+')
# real add/sub on the stack
op(0o63124, 'f', 'bin_a', '+')
op(0o63130, 'f', 'bin_a', '-')
op(0o63134, 'k', 'bin_a', '-')
op(0o63156, 'k', 'bin_rk', '-')
# real add/sub in place at an address on the stack
op(0o62416, 'k', 'rind_lit', '+')
op(0o62456, 'k', 'rind_lit', '-')
op(0o62424, 'f', 'rind_v', '+')
op(0o62430, 'f', 'rind_v', '-')
op(0o62434, 'k', 'rind_v', '-')
op(0o62446, 'k', 'rind_v', '+')
op(0o62466, '', 'rind_pop', '+')
op(0o62504, 'f', 'bin_a', '*')
op(0o60212, 'f', 'bin_a', '/')
op(0o60776, 'f', 'bin_v', '*', 'i')
op(0o46672, 'v', 'upd_pop', '+')
op(0o46752, 'kv', 'upd_k', '-')
op(0o62254, '', 'conv', 'INTB', 'i')
op(0o62262, '', 'conv', 'DBLE', 'd')
op(0o47520, '', 'bin', '**', 'r')
op(0o61750, '', 'bin', '**', 'i')
op(0o60520, '', 'bin', '**', 'r')
op(0o44770, 'f', 'bin_v', '-', 'i')
op(0o47462, '', 'nip')
op(0o47740, '', 'storeres_ind', 'i')
op(0o55272, 'k', 'dadd_a')
op(0o45272, 'f', 'store_a', 'r')
op(0o45226, 'f', 'storeres_a', 'r')
op(0o62144, '', 'conv', 'IDINT', 'i')

# array element: (index source, element size, base kind, addr|val)
IDX = {0o50276: ('s', 1, 'k', 'addr'), 0o50302: ('l', 1, 'k', 'val'), 0o50304: ('s', 1, 'k', 'val'),
       0o50312: ('v', 1, 'k', 'addr'), 0o50316: ('v', 1, 'k', 'val'),
       0o50322: ('l', 4, 'f', 'addr'), 0o50324: ('s', 4, 'f', 'addr'), 0o50334: ('l', 4, 'f', 'val'), 0o50336: ('s', 4, 'f', 'val'),
       0o50356: ('v', 4, 'f', 'addr'), 0o50362: ('v', 4, 'f', 'val'),
       0o50366: ('l', 1, 'f', 'addr'), 0o50370: ('s', 1, 'f', 'addr'), 0o50374: ('l', 1, 'f', 'val'), 0o50376: ('s', 1, 'f', 'val'),
       0o50404: ('v', 1, 'f', 'addr'), 0o50410: ('v', 1, 'f', 'val'),
       0o50414: ('l', 2, 'k', 'addr'), 0o50416: ('s', 2, 'k', 'addr'), 0o50424: ('l', 2, 'k', 'val'), 0o50426: ('s', 2, 'k', 'val'),
       0o50436: ('v', 2, 'k', 'addr'), 0o50442: ('v', 2, 'k', 'val'),
       0o50446: ('l', 4, 'k', 'addr'), 0o50450: ('s', 4, 'k', 'addr'), 0o50460: ('l', 4, 'k', 'val'), 0o50462: ('s', 4, 'k', 'val'),
       0o50502: ('v', 4, 'k', 'addr'), 0o50506: ('v', 4, 'k', 'val'),
       0o50512: ('l', 8, 'k', 'addr'), 0o50514: ('s', 8, 'k', 'addr'), 0o50526: ('l', 8, 'k', 'val'), 0o50530: ('s', 8, 'k', 'val'),
       0o50546: ('v', 8, 'k', 'addr'), 0o50552: ('v', 8, 'k', 'val')}
for a, (src, sz, bk, mode) in IDX.items():
    op(a, ('' if src == 's' else 'k' if src == 'l' else 'v') + bk, 'idx', src, sz, bk, mode)

NAMES = {0o46012: 'MOD', 0o46052: 'MAX0', 0o46076: 'MIN0', 0o46122: 'SIGN', 0o46150: 'ISIGN', 0o47744: 'AMIN1',
         0o47750: 'MIN1', 0o47754: 'MAX1', 0o47766: 'AMAX1', 0o56532: 'ALOG', 0o57442: 'COS', 0o57476: 'SIN',
         0o60016: 'SQRT', 0o61072: 'ATAN2', 0o43530: 'GETLIN', 0o44110: 'PAGE0', 0o62300: 'AINT',
         0o43670: 'RANDOM', 0o43750: 'OUT', 0o44060: 'OUTZ', 0o44100: 'PAGE', 0o44204: 'DELAY',
         0o44344: 'MATCH', 0o44376: 'AND8', 0o44432: 'ABS', 0o44450: 'IABS', 0o44470: 'INT', 0o45752: 'FLOAT'}

SYMS = {}
ARRS = {}
EXTENT = []
REALS = set()
RAW = False
try:
    exec(open(os.path.join(HERE, 'syms.py')).read())
except FileNotFoundError:
    pass
class Rout:
    pass

class Seg:
    def __init__(self, name):
        self.name = name
        self.mem, self.lo, self.hi = R.segmem(name)
        self.rts = R.routines(name)
        self.allr = {}
        for s in R.SEGS:
            for a, c, n, k in R.routines(s[0]):
                self.allr.setdefault(a, n.strip())
        for s in R.SEGS:
            if s[0] == name:
                for a, c, n, k in self.rts: self.allr[a] = n.strip()
    def w(self, a): return self.mem[a] | self.mem[a + 1] << 8
    def real(self, a): return f2py(self.w(a), self.w(a + 2))
    def stubname(self, a):
        if a in NAMES: return NAMES[a]
        if a in self.allr: return self.allr[a]
        if 0o1172 <= a < 0o1700 and self.w(a) == 0o4537:
            off, tg = self.w(a + 4), self.w(a + 6)
            ov = 'ov%d' % (off // 6)
            for b, c, n, k in R.routines(ov):
                if b == tg: return n.strip()
            return '%s@%06o' % (ov, tg)
        return 'SUB%06o' % a

class Expr:
    def __init__(self, s, t, prec=9): self.s, self.t, self.prec = s, t, prec
    def __str__(self): return self.s

def par(e, p):
    return '(' + e.s + ')' if e.prec < p else e.s

PREC = {'.OR.': 1, '.AND.': 2, '.NOT.': 3, 'rel': 4, '+': 5, '-': 5, '*': 6, '/': 6, '**': 8}

class Dec:
    def __init__(self, seg, rt, nxt, gsyms):
        self.seg, self.rt = seg, rt
        a, c, n, k = rt
        self.start, self.code, self.name, self.nf = a, c, n.strip(), k
        self.end = nxt
        self.formals = {a + 12 + 2 * i: 'A%d' % (i + 1) for i in range(k)} if n != 'MAIN' else {}
        self.gsyms = dict(SYMS)
        self.gsyms.update(gsyms)
        self.lines = {}
        self.labels = set()
        self.unknown = set()
    def vname(self, a, kind='v'):
        if a in self.formals: return self.formals[a]
        if a in self.gsyms and not any(e[0] == a for e in EXTENT): return self.gsyms[a]
        for st, en, nm, sz, ds in EXTENT:
            if st <= a < en and (a - st) % sz == 0:
                k = (a - st) // sz
                if len(ds) == 1: return '%s(%d)' % (nm, k + 1)
                return '%s(%d,%d)' % (nm, k % ds[0] + 1, k // ds[0] + 1)
        if self.start <= a < self.end: return 'L%o' % a
        return 'G%o' % a
    def rname(self, a):
        n = self.vname(a)
        if n.startswith('L') and self.start <= a < self.code and a not in self.assigned and a not in self.passed:
            return fmtfh(self.seg.w(a), self.seg.w(a + 2))
        return n
    def iname(self, a):
        n = self.vname(a)
        if n.startswith('L') and self.start <= a < self.code and a not in self.assigned and a not in self.passed:
            v = self.seg.w(a)
            return str(v - 65536 if v > 32767 else v)
        return n
    def deref(self, e):
        e = str(e)
        return e[1:] if e.startswith('&') else '*' + e
    def isconst(self, a):
        return self.start <= a < self.code and a not in self.assigned and a not in self.formals
    def constval(self, a):
        bs = bytes(self.seg.mem[a:a + 80])
        n = 0
        while n < len(bs) and (32 <= bs[n] < 127): n += 1
        if n >= 4: return "'" + bs[:min(n, 64)].decode() + "'"
        w0 = self.seg.w(a)
        return '%d|%s' % (w0 - 65536 if w0 > 32767 else w0, fmtf(f2py(w0, self.seg.w(a + 2))))
    def argstr(self, e):
        s = str(e)
        if s.startswith('&L'):
            try: a = int(s[2:], 8)
            except ValueError: return s
            if a in self.tmpconst: return '=%d' % self.tmpconst[a]
            if self.isconst(a): return s[1:] + '=' + self.constval(a)
        return s
    def addrof(self, e):
        s = str(e)
        if s.startswith('&L'):
            try: return int(s[2:], 8)
            except ValueError: return None
        return None
    def outtext(self, nm, raw):
        a = self.addrof(raw[0])
        if a is None: return self.argstr(raw[0])
        mem = self.seg.mem
        def asciz(a):
            out = ''
            while mem[a] not in (0, 0o200): out += chr(mem[a]); a += 1
            return out, mem[a] == 0o200
        if nm == 'OUTZ' or len(raw) == 1:
            t, nocr = asciz(a)
            return repr(t) + ('[noCR]' if nocr else '')
        b = self.addrof(raw[1])
        n = None
        if b is not None:
            if b in self.tmpconst: n = self.tmpconst[b]
            elif self.isconst(b) or b not in self.assigned:
                v = self.seg.w(b); n = v - 65536 if v > 32767 else v
        if n is None: return '<%s>%s' % (self.argstr(raw[0]), '')
        t = bytes(mem[a:a + abs(n)]).replace(b'\0', b'').decode('latin-1')
        return 'T' + repr(t) + ('' if n >= 0 else '[noCR]')
    def arrname(self, base, sz):
        if base in ARRS: return ARRS[base]
        a = (base + sz) & 0xffff
        return self.vname(a)
    def addr(self, a):
        """a literal word used as an address or constant"""
        if a in self.formals: return '&' + self.formals[a]
        if a in self.gsyms: return '&' + self.gsyms[a]
        if self.start <= a < self.end and a >= self.code - 0 and False: return 'lab%o' % a
        if self.start <= a < self.end: return '&L%o' % a
        if 0o1000 <= a < 0o124642: return '&' + self.vname(a)
        return str(a - 65536 if a > 32767 else a)
    def decode(self, a):
        seg = self.seg
        o = seg.w(a)
        if o not in OPS:
            return None
        kinds, h, extra = OPS[o]
        opn = [seg.w(a + 2 + 2 * i) for i in range(len(kinds))]
        ln = 2 + 2 * len(kinds)
        if h == 'cgoto':
            n = seg.w(a + 2)
            opn = [n] + [seg.w(a + 4 + 2 * i) for i in range(n)]
            ln = 4 + 2 * n
        return o, kinds, h, extra, opn, ln
    def flow(self):
        todo = [self.code]; seen = set()
        self.insns = {}
        while todo:
            a = todo.pop()
            while a not in seen and self.start <= a < self.end:
                seen.add(a)
                d = self.decode(a)
                if d is None:
                    self.unknown.add((a, self.seg.w(a))); break
                o, kinds, h, extra, opn, ln = d
                self.insns[a] = d
                nxt = a + ln
                if h in ('br', 'doend_k', 'doend_v', 'doend_f'):
                    todo.append(opn[-1]); self.labels.add(opn[-1])
                if h == 'aif':
                    for t in opn: todo.append(t); self.labels.add(t)
                    break
                if h == 'goto':
                    todo.append(opn[0]); self.labels.add(opn[0]); break
                if h == 'cgoto':
                    for t in opn[1:]: todo.append(t); self.labels.add(t)
                if h in ('ret', 'retv', 'agoto'): break
                if h == 'assign_kv' and self.start <= opn[0] < self.end and opn[0] >= self.code:
                    todo.append(opn[0]); self.labels.add(opn[0])
                if h == 'call' and opn[1] in (0o50152,): break
                a = nxt
    def run(self):
        self.flow()
        self.pres = '$RES'
        self.assigned = set()
        self.passed = set(opn[0] for (o, kinds, h, extra, opn, ln) in self.insns.values() if h == 'push_k')
        self.tmpconst = {}
        cnt = {}
        for a, (o, kinds, h, extra, opn, ln) in self.insns.items():
            for k, v in zip(kinds, opn):
                if k in 'v' or (k == 'k' and h.startswith(('store', 'assign', 'upd', 'rupd'))):
                    pass
            if h.startswith(('store', 'assign', 'upd', 'rupd', 'negv', 'storekeep')) and opn:
                self.assigned.add(opn[-1])
            if h == 'assign_kv': cnt[opn[1]] = cnt.get(opn[1], 0) + 1; self.tmpconst[opn[1]] = opn[0] - (65536 if opn[0] > 32767 else 0)
        other = set()
        for a, (o, kinds, h, extra, opn, ln) in self.insns.items():
            if h in ('assign_kv', 'push_k'): continue
            other.update(opn)
            if h == 'idx': other.update(x + d for x in opn for d in (1, 2, 4, 8))
        for k, n in cnt.items():
            if n > 1 or not (self.start <= k < self.code) or k in other: self.tmpconst.pop(k, None)
        out = []
        st = []
        def flush():
            for e in st: out.append((None, '    push %s' % e))
            st.clear()
        def pop():
            return st.pop() if st else Expr('<stk>', '?')
        def emit(s): out.append((cur, ('%06o ' % cur if RAW else '') + '    ' + s))
        cur = None
        cond = None
        for a in sorted(self.insns):
            o, kinds, h, extra, opn, ln = self.insns[a]
            cur = a
            if a in self.labels:
                flush(); out.append((a, '%o:' % a))
            V = lambda i: self.vname(opn[i])
            if h == 'push_k': st.append(Expr(self.addr(opn[0]), 'k'))
            elif h == 'push': st.append(Expr(self.iname(opn[0]) if extra[0] == 'i' else V(0), extra[0]))
            elif h == 'push_rk': st.append(Expr(fmtfh(opn[0], 0), 'r'))
            elif h == 'push_r':
                st.append(Expr(self.rname(opn[0]), 'r'))
            elif h == 'push_d': st.append(Expr(self.vname(opn[0]), 'd'))
            elif h == 'push_b': st.append(Expr(self.vname(opn[0]), 'b'))
            elif h == 'dup':
                e = pop(); st.append(e)
                st.append(e if (e.s.replace('.', '').replace('_', '').isalnum()) else Expr('dup<' + e.s + '>', e.t))
            elif h == 'pushres': st.append(Expr(self.pres, extra[0])); self.pres = '$RES'
            elif h in ('store',): emit('%s = %s' % (V(0), pop()))
            elif h == 'store_a': emit('%s = %s' % (self.vname(opn[0]), pop()))
            elif h == 'storeb_v': emit('%s = %s' % (V(0), pop()))
            elif h == 'storekeep': e = pop(); emit('%s = %s' % (V(0), e)); st.append(Expr(V(0), e.t))
            elif h == 'storekeep_a': e = pop(); emit('%s = %s' % (self.vname(opn[0]), e)); st.append(Expr(self.vname(opn[0]), e.t))
            elif h == 'store_ind_below':
                v = pop(); ad = pop(); emit('%s = %s' % (self.deref(ad), v))
            elif h == 'store_ind':
                v = pop(); ad = pop(); emit('%s = %s' % (self.deref(ad), v))
            elif h == 'store_ind_k': ad = pop(); emit('%s = %s' % (self.deref(ad), opn[0] - (65536 if opn[0] > 32767 else 0)))
            elif h == 'store_ind_v': ad = pop(); emit('%s = %s' % (self.deref(ad), V(0)))
            elif h == 'store_ind_c': ad = pop(); emit('%s = %s' % (self.deref(ad), extra[0]))
            elif h == 'store_ind_a': ad = pop(); emit('%s = %s' % (self.deref(ad), self.vname(opn[0])))
            elif h == 'assign_kv':
                k = opn[0]
                ks = ('lab%o' % k) if (self.code <= k < self.end and k in self.labels) else self.addr(k) if k >= 0o1000 else str(k)
                if opn[1] not in self.tmpconst: emit('%s = %s' % (self.vname(opn[1]), ks))
            elif h == 'assign_vv': emit('%s = %s' % (V(1), V(0)))
            elif h == 'assign_vv_rev': emit('%s = %s' % (V(1), V(0)))
            elif h == 'assign_c': emit('%s = %s' % (V(0), extra[0]))
            elif h == 'assign_ca': emit('%s = %s' % (self.vname(opn[0]), extra[0]))
            elif h == 'assign_aa': emit('%s = %s' % (self.vname(opn[1]), self.rname(opn[0]) if extra[0] == 'r' else self.vname(opn[0])))
            elif h == 'assign_rk': emit('%s = %s' % (self.vname(opn[1]), fmtfh(opn[0], 0)))
            elif h == 'storeres_a': emit('%s = %s' % (self.vname(opn[0]), self.pres)); self.pres = '$RES'
            elif h == 'storeres': emit('%s = %s' % (V(0), self.pres)); self.pres = '$RES'
            elif h == 'storeres_ind': ad = pop(); emit('%s = %s' % (self.deref(ad), self.pres)); self.pres = '$RES'
            elif h == 'popres': emit('$RES = %s' % pop())  # function value
            elif h == 'bin':
                b = pop(); x = pop(); p = PREC[extra[0]]
                st.append(Expr('%s %s %s' % (par(x, p), extra[0], par(b, p + 1)), extra[1], p))
            elif h == 'bin_k':
                x = pop(); p = PREC[extra[0]]
                st.append(Expr('%s %s %d' % (par(x, p), extra[0], opn[0] - (65536 if opn[0] > 32767 else 0)), 'i', p))
            elif h == 'bin_rk':
                x = pop(); p = PREC[extra[0]]
                st.append(Expr('%s %s %s' % (par(x, p), extra[0], fmtfh(opn[0], 0)), 'r', p))
            elif h == 'bin_v':
                x = pop(); p = PREC[extra[0]]
                st.append(Expr('%s %s %s' % (par(x, p), extra[0], V(0)), extra[1], p))
            elif h == 'bin_a':
                x = pop(); p = PREC[extra[0]]
                st.append(Expr('%s %s %s' % (par(x, p), extra[0], self.rname(opn[0])), 'r', p))
            elif h == 'bin_c':
                x = pop(); st.append(Expr('%s %s %s' % (par(x, 5), extra[0], extra[1]), 'i', 5))
            elif h == 'upd_k': emit('%s = %s %s %d' % (V(1), V(1), extra[0], opn[0]))
            elif h == 'upd_v': emit('%s = %s %s %s' % (V(1), V(1), extra[0], V(0)))
            elif h == 'upd_c': emit('%s = %s %s %s' % (V(0), V(0), extra[0], extra[1]))
            elif h == 'rupd_lit': emit('%s = %s %s %s' % (self.vname(opn[1]), self.vname(opn[1]), extra[0], fmtfh(opn[0], 0)))
            elif h == 'rupd_v': emit('%s = %s %s %s' % (self.vname(opn[1]), self.vname(opn[1]), extra[0], self.rname(opn[0])))
            elif h == 'rupd_pop': emit('%s = %s %s %s' % (self.vname(opn[0]), self.vname(opn[0]), extra[0], pop()))
            elif h == 'rind_lit': ad = pop(); emit('%s = %s %s %s' % (self.deref(ad), self.deref(ad), extra[0], fmtfh(opn[0], 0)))
            elif h == 'rind_v': ad = pop(); emit('%s = %s %s %s' % (self.deref(ad), self.deref(ad), extra[0], self.rname(opn[0])))
            elif h == 'rind_pop': v = pop(); ad = pop(); emit('%s = %s %s %s' % (self.deref(ad), self.deref(ad), extra[0], v))
            elif h == 'upd_pop': emit('%s = %s + %s' % (V(0), V(0), pop()))
            elif h == 'nip': x = pop(); y = pop(); emit('drop %s' % y); st.append(x)
            elif h == 'dadd_a': x = pop(); st.append(Expr('%s + %s' % (par(x, 5), self.vname(opn[0])), 'd', 5))
            elif h == 'neg': x = pop(); st.append(Expr('-' + par(x, 7), x.t, 7))
            elif h == 'negv': emit('%s = -%s' % (self.vname(opn[0]), self.vname(opn[0])))
            elif h == 'un': x = pop(); st.append(Expr(extra[0] + par(x, 3), 'i', 3))
            elif h == 'conv': x = pop(); st.append(Expr('%s(%s)' % (extra[0], x), extra[1]))
            elif h == 'drop': x = pop(); y = pop(); emit('drop %s, %s' % (x, y))
            elif h == 'drop2': x = pop(); emit('drop %s' % x)
            elif h == 'tst': cond = (pop(), '0')
            elif h == 'rtst': cond = (pop(), '0.0')
            elif h == 'cmp_ss': b = pop(); x = pop(); cond = (x, str(b))
            elif h == 'tst_v': cond = (Expr(('HI(%s)' if (opn[0] in REALS and o == 0o47042) else '%s') % V(0), 'i'), '0')
            elif h == 'tstb_v': cond = (Expr(V(0), 'b'), '0')
            elif h == 'cmp_k': cond = (pop(), str(opn[0] - (65536 if opn[0] > 32767 else 0)))
            elif h == 'cmp_v': cond = (pop(), self.iname(opn[0]))
            elif h == 'cmp_vrev': cond = (Expr(V(0), 'i'), str(pop()))
            elif h == 'cmp_vk': cond = (Expr(V(0), 'i'), str(opn[1] - (65536 if opn[1] > 32767 else 0)))
            elif h == 'cmp_vv': cond = (Expr(V(0), 'i'), self.iname(opn[1]))
            elif h == 'rcmp_arev': b = pop(); cond = (Expr(self.rname(opn[0]), 'r'), str(b))
            elif h == 'rcmp': b = pop(); x = pop(); cond = (x, str(b))
            elif h == 'rcmp_ak': cond = (Expr(self.vname(opn[0]), 'r'), fmtfh(opn[1], 0))
            elif h == 'rcmp_k': cond = (pop(), fmtfh(opn[0], 0))
            elif h == 'rcmp_aa': cond = (Expr(self.rname(opn[0]), 'r'), self.rname(opn[1]))
            elif h == 'rcmp_a': cond = (pop(), self.rname(opn[0]))
            elif h == 'dcmp_aa': cond = (Expr(self.vname(opn[0]), 'd'), self.vname(opn[1]))
            elif h == 'rel':
                x, y = cond if cond else (Expr('?', '?'), '?')
                st.append(Expr('%s %s %s' % (par(x, 5), extra[0], y), 'b', 4)); cond = None
            elif h == 'br':
                x, y = cond if cond else (Expr('?', '?'), '?')
                flush()
                emit('IF (%s %s %s) GOTO %o' % (par(x, 5) if isinstance(x, Expr) else x, {'LE': '.LE.', 'EQ': '.EQ.', 'GT': '.GT.', 'GE': '.GE.', 'NE': '.NE.', 'LT': '.LT.'}[extra[0]], y, opn[0]))
                # conditional branch ops are often chained on the same flags
            elif h == 'goto': flush(); emit('GOTO %o' % opn[0])
            elif h == 'doend_k': flush(); emit('%s = %s + 1; IF (%s .LE. %d) GOTO %o' % (V(0), V(0), V(0), opn[1], opn[2]))
            elif h == 'doend_v': flush(); emit('%s = %s + 1; IF (%s .LE. %s) GOTO %o' % (V(0), V(0), V(0), V(1), opn[2]))
            elif h == 'doend_f': flush(); emit('%s = %s + 1; IF (%s .LE. %s) GOTO %o' % (self.vname(opn[0]), self.vname(opn[0]), self.vname(opn[0]), V(1), opn[2]))
            elif h == 'agoto': flush(); emit('GOTO %s' % V(0))
            elif h == 'cgoto': x = pop(); flush(); emit('GOTO (%s), %s' % (', '.join('%o' % t for t in opn[1:]), x))
            elif h == 'aif':
                x, y = cond if cond else (Expr('?', '?'), '?')
                flush(); emit('IF (%s - %s) %o, %o, %o' % (x, y, *opn))
            elif h == 'call':
                n, tg = opn
                raw = [pop() for _ in range(n)]
                args = [self.argstr(x) for x in raw]
                nm = self.seg.stubname(tg)
                if nm in ('OUT', 'OUTZ') and raw:
                    args[0] = self.outtext(nm, raw)
                txt = '%s(%s)' % (self.seg.stubname(tg), ', '.join(args))
                nx = self.insns.get(a + ln)
                if nx and nx[2] in ('pushres', 'storeres', 'storeres_a', 'storeres_ind', 'popres'):
                    self.pres = txt
                else:
                    emit('CALL ' + txt)
            elif h == 'calli':
                n, tg = opn
                args = [str(pop()) for _ in range(n)]
                flush()
                emit('CALL *%s(%s)' % (V(1), ', '.join(args)))
            elif h == 'ret': flush(); emit('RETURN')
            elif h == 'retv': flush(); emit('RETURN %s' % self.vname(opn[0]))
            elif h == 'isn': flush()
            elif h == 'idx':
                src, sz, bk, mode = extra
                if src == 's': i = pop(); base = opn[0]
                elif src == 'l': i = str(opn[0]); base = opn[1]
                else: i = self.vname(opn[0]); base = opn[1]
                t = {1: 'b', 2: 'i', 4: 'r', 8: 'd'}[sz]
                bn = self.vname(base) if bk == 'f' else self.arrname(base, sz)
                es = '%s[%s]' % (bn, i)
                st.append(Expr(es if mode == 'val' else '&' + es, t if mode == 'val' else 'k'))
            elif h == 'nop': pass
            else:
                flush(); emit('?? %s' % h)
        flush()
        return out

def main():
    global RAW
    if sys.argv[1] == '-r': RAW = True; del sys.argv[1]
    segs = [s[0] for s in R.SEGS] if sys.argv[1] == 'all' else [sys.argv[1]]
    want = set(sys.argv[2:])
    unk = {}
    for sname in segs:
        seg = Seg(sname)
        rts = seg.rts
        if sname == 'root': rts = [(0o6770, 0o10446, 'MAIN', 0)] + rts
        for i, rt in enumerate(rts):
            nxt = rts[i + 1][0] if i + 1 < len(rts) else seg.hi
            if sname == 'root' and rt[2].strip() == 'SKIP': nxt = 0o43670
            d = Dec(seg, rt, nxt, {})
            if want and d.name not in want: continue
            out = d.run()
            for a, op_ in d.unknown: unk.setdefault(op_, []).append('%s:%o' % (d.name, a))
            print('==== %s %s at %o (code %o, %d formals)' % (sname, d.name, d.start, d.code, d.nf))
            for a, s in out: print(s)
    if unk:
        print('UNKNOWN OPS:', file=sys.stderr)
        for o, l in sorted(unk.items()): print('  %06o %d %s' % (o, len(l), ' '.join(l[:6])), file=sys.stderr)

if __name__ == '__main__':
    main()
