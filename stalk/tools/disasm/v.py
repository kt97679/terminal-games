#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Compact view of the STALK listing with the compiler's idioms folded.

usage: v.py start end   (octal)

  MAP(l,r,c)   = R5 + l*512 + r*32 + c   (the map byte is at +27)
  ATTR(l,r,c)  = R5 + l*1024 + r*64 + c*2 (the attribute word is at +10772)
  rnd(a,b)     = a + trunc((b - a) * random), so a .. b-1
  for v := a to b / next v
"""
import os, re, sys
HERE = os.path.dirname(os.path.abspath(__file__))

NAMES = {}
try:
    for line in open(os.path.join(HERE, 'names.txt')):
        f = line.split('#')[0].split()
        if len(f) >= 2:
            NAMES['g' + f[0]] = f[1]
except FileNotFoundError:
    pass


def load(s, e):
    out = []
    last = -1
    for line in open(os.path.join(HERE, 'stalk-full.dis')):
        m = re.match(r'([0-7]{6}) .{20} (.{9}) (.*)$', line.rstrip('\n'))
        if m:
            a = int(m.group(1), 8)
            last = a
            if s <= a < e:
                ins = m.group(3)
                note = ''
                if ' ; ' in ins:
                    ins, note = ins.split(' ; ', 1)
                out.append([a, m.group(2).strip(), ins.strip(), note.strip()])
        elif line.startswith('        ; case') and s <= last + 2 < e:
            out.append([None, '', line.strip(), ''])
    return out


def name(x):
    return re.sub(r'\bg[0-7]+\b', lambda m: NAMES.get(m.group(0), m.group(0)), x)


def fold(L):
    res = []
    i = 0
    def ins(k):
        return L[i + k][2] if i + k < len(L) and L[i + k][0] is not None else ''
    def labeled(k):
        return any(L[i + j][1] for j in range(1, k) if i + j < len(L))
    while i < len(L):
        a, lab, t, note = L[i]
        if a is None:
            res.append((None, '', t)); i += 1; continue
        m = re.match(r'MOV (\S+),R0$', t)
        # map / attr address
        if m and ins(1) == 'SWAB R0' and ins(2) == 'BIC #377,R0' and ins(3) == 'ASL R0':
            lv = m.group(1)
            if ins(4) == 'ADD R5,R0':
                mr = re.match(r'MOV (\S+),R1$', ins(5))
                if mr and all(ins(6 + k) == 'ASL R1' for k in range(5)) and ins(11) == 'ADD R0,R1':
                    mc = re.match(r'ADD (\S+),R1$', ins(12))
                    if mc and not labeled(13):
                        res.append((a, lab, 'R1 = MAP(%s,%s,%s)' % (lv, mr.group(1), mc.group(1))))
                        i += 13; continue
                if ins(5).startswith('ADD ') and ins(5).endswith(',R0') and not labeled(6):
                    res.append((a, lab, 'R0 = MAP(%s,0,%s)' % (lv, ins(5)[4:-3])))
                    i += 6; continue
            if ins(4) == 'ASL R0' and ins(5) == 'ADD R5,R0':
                mr = re.match(r'MOV (\S+),R1$', ins(6))
                if mr and all(ins(7 + k) == 'ASL R1' for k in range(6)) and ins(13) == 'ADD R0,R1':
                    mc = re.match(r'MOV (\S+),R0$', ins(14))
                    if mc and ins(15) == 'ASL R0' and ins(16) == 'ADD R1,R0' and not labeled(17):
                        res.append((a, lab, 'R0 = ATTR(%s,%s,%s)' % (lv, mr.group(1), mc.group(1))))
                        i += 17; continue
        # for loops
        m = re.match(r'MOV R5,R0$', t)
        if m and re.match(r'ADD #([0-7]+),R0$', ins(1)) and ins(2) == 'MOV R0,-(SP)' and ins(5) == 'MOV 2(SP),@4(SP)':
            v = 'g' + re.match(r'ADD #([0-7]+),R0$', ins(1)).group(1)
            lo = ins(3)[4:-6] if ins(3).endswith(',-(SP)') else ins(3)
            hi = ins(4)[4:-6] if ins(4).endswith(',-(SP)') else ins(4)
            if ins(3) == 'CLR -(SP)': lo = '0'
            if ins(4) == 'CLR -(SP)': hi = '0'
            res.append((a, lab, 'for %s := %s to %s do' % (v, lo, hi)))
            i += 6
            # skip the compare and exit test
            if ins(0).startswith('CMP @4(SP),(SP)') and ins(1).startswith('BLE') and ins(2).startswith('JMP'):
                res.append((L[i][0], L[i][1], '  (loop test, exit to %s)' % ins(2)[4:]))
                i += 3
            continue
        if t == 'INC @4(SP)' and ins(1).startswith('JMP '):
            res.append((a, lab, 'next (back to %s)' % ins(1)[4:]))
            i += 2; continue
        # rnd(a,b)
        if t == 'CLR -(SP)' and ins(3) == 'JSR PC,1046':
            lo = '0' if ins(1) == 'CLR -(SP)' else ins(1)[4:-6]
            hi = '0' if ins(2) == 'CLR -(SP)' else ins(2)[4:-6]
            dst = ins(4)
            if dst.startswith('MOV (SP)+,'):
                res.append((a, lab, '%s = rnd(%s,%s)' % (dst[10:], lo, hi)))
                i += 5
            else:
                res.append((a, lab, 'push rnd(%s,%s)' % (lo, hi)))
                i += 4
            continue
        # write string / char / int
        if ins(3).startswith('JSR PC,5264') and t.startswith('MOV #') and ins(1).startswith('MOV #'):
            res.append((a, lab, 'write %s' % L[i + 3][3].split('width)', 1)[-1].strip()))
            i += 4; continue
        if ins(2) == 'JSR PC,52224' and ins(1) == 'CLR -(SP)' and t.endswith(',-(SP)'):
            c = L[i + 2][3].split('width)', 1)[-1].strip()
            res.append((a, lab, 'putc %s' % (c or t[4:-6])))
            i += 3; continue
        if ins(2) == 'JSR PC,52306' and t.endswith(',-(SP)'):
            w = ins(1)[4:-6] if ins(1) != 'CLR -(SP)' else '0'
            res.append((a, lab, 'write_int %s:%s' % (t[4:-6], w)))
            i += 3; continue
        if t == 'JSR PC,52176':
            res.append((a, lab, 'writeln')); i += 1; continue
        if ins(2) == 'JSR PC,1216' and (t.endswith(',-(SP)') or t == 'CLR -(SP)') and (ins(1).endswith(',-(SP)') or ins(1) == 'CLR -(SP)'):
            c = '0' if ins(1) == 'CLR -(SP)' else ins(1)[4:-6]
            r = '0' if t == 'CLR -(SP)' else t[4:-6]
            res.append((a, lab, 'gotoxy(row %s, col %s)' % (r, c)))
            i += 3; continue
        res.append((a, lab, t + (('   ; ' + note) if note else '')))
        i += 1
    return res


def main():
    s, e = int(sys.argv[1], 8), int(sys.argv[2], 8)
    for a, lab, t in fold(load(s, e)):
        if a is None:
            print('        ' + t)
        else:
            print('%06o %-8s%s' % (a, lab, name(t)))


if __name__ == '__main__':
    main()
