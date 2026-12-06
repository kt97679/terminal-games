#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""decomp.py SAV DIS [from to] - DECUS C machine code (fulldis.py's listing) as rough pseudo-C.

Each function (JSR R5,csv$) is read straight through. Registers and the argument stack are kept as expressions,
so that the compiler's MOV/ADD/ASL chains read as one expression and a call reads f(a, b, c). A store or a call is
a statement; CMP/TST + a branch is an if-goto. At a label the registers are forgotten (named again). Strings that
constants point at are shown as literals. Only a reading aid: anything it does not know is printed as it is.
jj.sh was written from its output, the registers checked in the listing where it forgets them (at labels).
    python3 jj/tools/decomp.py jj/tools/JJ.SAV jj.dis 5340 24246 > jj.c
"""
import re, sys

sav, dis = sys.argv[1], sys.argv[2]
lo, hi = (int(sys.argv[3], 8), int(sys.argv[4], 8)) if len(sys.argv) > 4 else (0, 1 << 16)
d = open(sav, 'rb').read()
CSV, CRET = None, None


def string_at(a):
    if not (0o1000 <= a < len(d)):
        return None
    e = a
    while e < len(d) and d[e] != 0 and (32 <= d[e] < 127 or d[e] in (10, 13, 27, 14, 15)):
        e += 1
    if e < len(d) and d[e] == 0 and e - a >= 1:
        return repr(d[a:e].decode('latin1'))
    return None


def const(n):
    s = string_at(n) if n >= 0o1000 else None
    if s:
        return s
    if n >= 0o100000:
        return str(n - 0o200000)
    return str(n) if n < 0o1000 else '0%o' % n


class F:
    def __init__(self):
        self.r = ['R%d' % i for i in range(6)]
        self.stack = ['S0']
        self.fresh = 0
        self.out = []

    def reg(self, i):
        return self.r[i]

    def operand(self, s, size=2, write=False):
        """value of an operand (or the lvalue text when write)"""
        m = re.fullmatch(r'#(\d+)', s)
        if m:
            return const(int(m.group(1), 8))
        m = re.fullmatch(r'R([0-5])', s)
        if m:
            return self.r[int(m.group(1))]
        if s == 'SP':
            return 'SP'
        if s == '(SP)':
            return self.stack[-1]
        m = re.fullmatch(r'(\d+)\(R5\)', s)
        if m:
            n = int(m.group(1), 8)
            n = n - 0o200000 if n >= 0o100000 else n
            return 'a%d' % ((n - 4) // 2 + 1) if n >= 4 else 'l%d' % -n
        m = re.fullmatch(r'(\d+)\(SP\)', s)
        if m:
            k = int(m.group(1), 8) // 2
            return self.stack[-1 - k] if k < len(self.stack) else 'SP[%d]' % k
        m = re.fullmatch(r'\(R([0-5])\)', s)
        if m:
            return '%s[%s]' % ('*b' if size == 1 else '*', self.r[int(m.group(1))])
        m = re.fullmatch(r'\(R([0-5])\)\+', s)
        if m:
            i = int(m.group(1)); v = '%s[%s]' % ('*b' if size == 1 else '*', self.r[i])
            self.r[i] = '(%s+%d)' % (self.r[i], size if i < 6 else 2)
            return v
        m = re.fullmatch(r'-\(R([0-5])\)', s)
        if m:
            i = int(m.group(1))
            self.r[i] = '(%s-%d)' % (self.r[i], size)
            return '%s[%s]' % ('*b' if size == 1 else '*', self.r[i])
        m = re.fullmatch(r'(\d+)\(R([0-5])\)', s)
        if m:
            n = int(m.group(1), 8)
            return '%s[%s+%s]' % ('*b' if size == 1 else '*', self.r[int(m.group(2))], const(n))
        m = re.fullmatch(r'@(\d+)\(R([0-5])\)', s)
        if m:
            return '**[%s+%s]' % (self.r[int(m.group(2))], const(int(m.group(1), 8)))
        m = re.fullmatch(r'@#(\d+)', s)
        if m:
            return 'm%o' % int(m.group(1), 8)
        m = re.fullmatch(r'\d+', s)
        if m:
            return ('b%o' if size == 1 else 'g%o') % int(s, 8)
        return '<%s>' % s

    def store(self, dst, val, size=2):
        """dst = val"""
        m = re.fullmatch(r'R([0-5])', dst)
        if m:
            self.r[int(m.group(1))] = val
            return
        if dst == '(SP)':
            self.stack[-1] = val
            self.fresh = max(self.fresh, 1)
            return
        if dst == '-(SP)':
            self.stack.append(val)
            self.fresh += 1
            return
        lv = self.operand(dst, size, True)
        self.out.append('    %s = %s' % (lv, val))

    def modify(self, dst, fn, size=2):
        m = re.fullmatch(r'R([0-5])', dst)
        if m:
            i = int(m.group(1)); self.r[i] = fn(self.r[i]); return
        if dst == '(SP)':
            self.stack[-1] = fn(self.stack[-1]); return
        lv = self.operand(dst, size)
        self.out.append('    %s = %s' % (lv, fn(lv)))


def split_ops(s):
    depth, cur, out = 0, '', []
    for ch in s:
        if ch == ',' and depth == 0:
            out.append(cur); cur = ''
        else:
            depth += ch == '('; depth -= ch == ')'; cur += ch
    out.append(cur)
    return out


BR = {'BEQ': '==', 'BNE': '!=', 'BGT': '>', 'BGE': '>=', 'BLT': '<', 'BLE': '<=', 'BHI': '>u', 'BHIS': '>=u',
      'BLOS': '<=u', 'BLO': '<u', 'BCC': '>=u', 'BCS': '<u', 'BPL': '>=0?', 'BMI': '<0?'}

lines = [l for l in open(dis).read().split('\n') if re.match(r'\d{6} ', l)]
f = None
cond = None
last_table = last_bound = None
last_base = 0
for l in lines:
    a = int(l[:6], 8)
    if not (lo <= a < hi):
        continue
    m = re.match(r'\d{6} (?:\d{6} ?)+\s+(?:([SL])(\d+):)?\s*(\S+)\s*(.*?)\s*(;.*)?$', l)
    if not m:
        continue
    kind, lab, op, args = m.group(1), m.group(2), m.group(3), m.group(4)
    if op == 'JSR' and args.startswith('R5,'):
        if f:
            print('\n'.join(f.out))
        f = F()
        print('\n%06o f%o(...) {' % (a, a))
        continue
    if f is None:
        continue
    if kind == 'L':
        last_base = 0
        f.r = ['R%d' % i for i in range(6)]
        f.out.append('L%s:' % lab)
    ops = split_ops(args) if args else []
    size = 1 if op in ('MOVB', 'CMPB', 'BITB', 'BICB', 'BISB', 'CLRB', 'COMB', 'INCB', 'DECB', 'NEGB', 'TSTB',
                       'ASRB', 'ASLB', 'RORB', 'ROLB', 'ADCB', 'SBCB') else 2
    o = op[:-1] if size == 1 else op
    try:
        if o == 'MOV' and ops[1] == 'R1' and ops[0].startswith('#'):
            last_table = int(ops[0][1:], 8)
        if o == 'CMP' and ops[0] == 'R0' and ops[1].startswith('#'):
            last_bound = int(ops[1][1:], 8)
        if o == 'SUB' and ops[1] == 'R0' and ops[0].startswith('#'):
            last_base = int(ops[0][1:], 8)
        if o == 'MOV':
            v = f.operand(ops[0], size)
            f.store(ops[1], v, size)
            cond = (v, '0', 'CMP')
        elif o in ('ADD', 'SUB', 'BIS', 'BIC'):
            v = f.operand(ops[0], size)
            sym = {'ADD': '+', 'SUB': '-', 'BIS': '|', 'BIC': '&~'}[o]
            if ops[1] == 'SP' and o in ('ADD', 'SUB'):
                n = int(ops[0][1:], 8) // 2
                if o == 'ADD':
                    del f.stack[len(f.stack) - n:]
                else:
                    f.stack += ['t'] * n
                continue
            f.modify(ops[1], lambda x: '(%s %s %s)' % (x, sym, v), size)
            cond = ('(%s)' % ops[1], '0', 'CMP')
        elif o in ('INC', 'DEC', 'NEG', 'COM', 'ASL', 'ASR', 'CLR', 'SWAB', 'SXT', 'ROR', 'ROL', 'ADC', 'SBC'):
            fn = {'INC': lambda x: '(%s + 1)' % x, 'DEC': lambda x: '(%s - 1)' % x, 'NEG': lambda x: '-%s' % x,
                  'COM': lambda x: '~%s' % x, 'ASL': lambda x: '(%s * 2)' % x, 'ASR': lambda x: '(%s >> 1)' % x,
                  'CLR': lambda x: '0', 'SWAB': lambda x: 'swab(%s)' % x, 'SXT': lambda x: 'sxt',
                  'ROR': lambda x: 'ror(%s)' % x, 'ROL': lambda x: 'rol(%s)' % x, 'ADC': lambda x: '(%s + C)' % x,
                  'SBC': lambda x: '(%s - C)' % x}[o]
            if ops[0] == '(SP)+':
                f.stack.pop(); continue
            f.modify(ops[0], fn, size)
            cond = (f.operand(ops[0], size) if re.fullmatch(r'R[0-5]|\d+|\(SP\)', ops[0]) else '(%s)' % ops[0], '0', 'CMP')
        elif o in ('CMP', 'BIT'):
            if ops == ['(SP)+', '(SP)+']:
                f.stack.pop(); f.stack.pop(); f.fresh = 0; continue
            cond = (f.operand(ops[0], size), f.operand(ops[1], size), o)
        elif o == 'TST':
            if ops[0] == '(SP)+':
                f.stack.pop(); f.fresh = 0; continue
            cond = (f.operand(ops[0], size), '0', 'CMP')
        elif op in BR:
            x, y, k = cond if cond else ('?', '?', 'CMP')
            if k == 'BIT':
                c = '(%s & %s) %s 0' % (x, y, '==' if op == 'BEQ' else '!=')
            else:
                c = '%s %s %s' % (x, BR[op], y)
            f.out.append('    if (%s) goto L%s' % (c, args))
        elif op == 'BR':
            f.out.append('    goto L%s' % args)
        elif op == 'JMP' and re.fullmatch(r'@(\d+)\(R([01])\)', args):
            mm = re.fullmatch(r'@(\d+)\(R([01])\)', args)
            off = int(mm.group(1), 8)
            if mm.group(2) == '1':       # sparse: the values from the table MOV #T,R1 named before
                t = last_table; k = 0; vals = []
                while (d[t + 2 * k] | d[t + 2 * k + 1] << 8) != 0o177777:
                    vals.append(d[t + 2 * k] | d[t + 2 * k + 1] << 8); k += 1
                vals.append(-1)
                adr = [d[t + 2 * (k + 1 + j)] | d[t + 2 * (k + 1 + j) + 1] << 8 for j in range(k + 1)]
                f.out.append('    switch: ' + ', '.join('%d->L%o' % (v, a2) for v, a2 in zip(vals, adr)))
            else:                         # dense: JMP @T(R0), R0 = 2 * case, bounded by the CMP before
                n = int(last_bound) if last_bound is not None else 4
                adr = [d[off + 2 * j] | d[off + 2 * j + 1] << 8 for j in range(n + 1)]
                f.out.append('    switch(+%s): ' % last_base + ', '.join('%d->L%o' % (j, a2) for j, a2 in enumerate(adr)))
                last_base = 0
        elif op == 'JMP':
            if args == '24262':
                f.out.append('    return %s' % f.r[0])
            else:
                f.out.append('    goto %s   ; switch %s' % (args, f.r[0]))
        elif op == 'JSR' and args.startswith('PC,'):
            t = int(args[3:], 8)
            argv = ', '.join(reversed(f.stack[len(f.stack) - f.fresh:])) if f.fresh else ''
            f.fresh = 0
            f.out.append('    R0 = f%o(%s)' % (t, argv))
            f.r[0] = 'f%o()' % t
        elif op == 'MUL' or op == 'DIV':
            f.out.append('    ; %s %s' % (op, args))
        elif op == 'SOB':
            f.out.append('    if (--%s) goto L%s' % tuple(split_ops(args)))
        else:
            f.out.append('    ; %s %s' % (op, args))
    except Exception as e:
        f.out.append('    ; ?? %s %s (%s)' % (op, args, e))
if f:
    print('\n'.join(f.out))
