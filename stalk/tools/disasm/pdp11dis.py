#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""Small PDP-11 disassembler for RT-11 .SAV images (loaded at address 0).

usage: pdp11dis.py file.sav [start_octal ...]
Follows the code from the start address (and any given addresses) through
branches, jumps and subroutine calls, then prints the code in address order.
"""
import struct, sys

EMT = {0o340: '.TTYIN', 0o341: '.TTYOUT', 0o342: '.DSTAT', 0o343: '.FETCH', 0o344: '.CSIGEN',
       0o345: '.CSISPC', 0o346: '.LOCK', 0o347: '.UNLOCK', 0o350: '.EXIT', 0o351: '.PRINT',
       0o352: '.SRESET', 0o353: '.QSET', 0o354: '.SETTOP', 0o355: '.RCTRLO', 0o357: '.HRESET',
       0o374: 'EMT374(R0=code<<8|chan)', 0o375: 'EMT375(R0->block)'}
REG = ['R0', 'R1', 'R2', 'R3', 'R4', 'R5', 'SP', 'PC']
DOUBLE = {0o01: 'MOV', 0o02: 'CMP', 0o03: 'BIT', 0o04: 'BIC', 0o05: 'BIS', 0o06: 'ADD',
          0o11: 'MOVB', 0o12: 'CMPB', 0o13: 'BITB', 0o14: 'BICB', 0o15: 'BISB', 0o16: 'SUB'}
SINGLE = {0o0050: 'CLR', 0o0051: 'COM', 0o0052: 'INC', 0o0053: 'DEC', 0o0054: 'NEG', 0o0055: 'ADC',
          0o0056: 'SBC', 0o0057: 'TST', 0o0060: 'ROR', 0o0061: 'ROL', 0o0062: 'ASR', 0o0063: 'ASL',
          0o0001: 'JMP', 0o0003: 'SWAB', 0o0067: 'SXT', 0o0065: 'MFPI', 0o0066: 'MTPI',
          0o1050: 'CLRB', 0o1051: 'COMB', 0o1052: 'INCB', 0o1053: 'DECB', 0o1054: 'NEGB', 0o1055: 'ADCB',
          0o1056: 'SBCB', 0o1057: 'TSTB', 0o1060: 'RORB', 0o1061: 'ROLB', 0o1062: 'ASRB', 0o1063: 'ASLB',
          0o1064: 'MTPS', 0o1067: 'MFPS'}
BRANCH = {0o0004: 'BR', 0o0010: 'BNE', 0o0014: 'BEQ', 0o0020: 'BGE', 0o0024: 'BLT', 0o0030: 'BGT',
          0o0034: 'BLE', 0o1000: 'BPL', 0o1004: 'BMI', 0o1010: 'BHI', 0o1014: 'BLOS', 0o1020: 'BVC',
          0o1024: 'BVS', 0o1030: 'BCC', 0o1034: 'BCS'}
ZERO = {0: 'HALT', 1: 'WAIT', 2: 'RTI', 3: 'BPT', 4: 'IOT', 5: 'RESET', 6: 'RTT', 0o240: 'NOP',
        0o241: 'CLC', 0o242: 'CLV', 0o244: 'CLZ', 0o250: 'CLN', 0o257: 'CCC', 0o261: 'SEC',
        0o262: 'SEV', 0o264: 'SEZ', 0o270: 'SEN', 0o277: 'SCC'}


class Image:
    def __init__(self, data):
        self.d = data

    def w(self, a):
        return struct.unpack_from('<H', self.d, a)[0] if 0 <= a < len(self.d) - 1 else None


def operand(img, mode, reg, pc):
    """returns (text, extra words used, absolute address referenced or None)"""
    r = REG[reg]
    if reg == 7 and mode in (2, 3, 6, 7):
        x = img.w(pc)
        if mode == 2:
            return '#%o' % x, 1, None
        if mode == 3:
            return '@#%o' % x, 1, x
        t = (pc + 2 + x) & 0o177777
        return ('%o' % t if mode == 6 else '@%o' % t), 1, t
    if mode == 0: return r, 0, None
    if mode == 1: return '(%s)' % r, 0, None
    if mode == 2: return '(%s)+' % r, 0, None
    if mode == 3: return '@(%s)+' % r, 0, None
    if mode == 4: return '-(%s)' % r, 0, None
    if mode == 5: return '@-(%s)' % r, 0, None
    x = img.w(pc)
    return ('%s%o(%s)' % ('' if mode == 6 else '@', x, r)), 1, None


def decode(img, a):
    """returns (text, length in bytes, targets, falls_through)"""
    op = img.w(a)
    if op is None:
        return '???', 2, [], False
    pc = a + 2
    if op in ZERO:
        n = ZERO[op]
        return n, 2, [], n not in ('HALT', 'RTI', 'RTT')
    if op & 0o177770 == 0o000200:
        return 'RTS %s' % REG[op & 7], 2, [], False
    hi4 = op >> 12
    if (op >> 12) & 0o7 and (op >> 12) & 0o7 != 7:
        code = (op >> 12) & 0o17
        if code in DOUBLE:
            s, n1, t1 = operand(img, (op >> 9) & 7, (op >> 6) & 7, pc)
            d, n2, t2 = operand(img, (op >> 3) & 7, op & 7, pc + 2 * n1)
            refs = [t for t in (t1, t2) if t is not None]
            ft = not ((op & 0o77) == 0o07 and DOUBLE[code] in ('MOV',))  # MOV x,PC
            return '%s %s,%s' % (DOUBLE[code], s, d), 2 + 2 * (n1 + n2), [('ref', t) for t in refs], ft
    top10 = op >> 6
    if top10 in SINGLE:
        d, n, t = operand(img, (op >> 3) & 7, op & 7, pc)
        name = SINGLE[top10]
        if name == 'JMP':
            tg = []
            if (op >> 3) & 7 == 6 and op & 7 == 7:
                tg = [('jmp', t)]
            elif (op >> 3) & 7 == 3 and op & 7 == 7:
                tg = [('ref', t)]
            return 'JMP %s' % d, 2 + 2 * n, tg, False
        return '%s %s' % (name, d), 2 + 2 * n, ([('ref', t)] if t is not None else []), True
    key = (op & 0o177400) >> 6
    if key in BRANCH:
        name = BRANCH[key]
        off = op & 0o377
        if off & 0o200: off -= 0o400
        t = (pc + 2 * off) & 0o177777
        return '%s %o' % (name, t), 2, [('br', t)], name != 'BR'
    if op & 0o177000 == 0o004000:  # JSR
        d, n, t = operand(img, (op >> 3) & 7, op & 7, pc)
        tg = [('call', t)] if ((op >> 3) & 7 == 6 and op & 7 == 7) else ([('ref', t)] if t else [])
        return 'JSR %s,%s' % (REG[(op >> 6) & 7], d), 2 + 2 * n, tg, True
    if op & 0o177000 == 0o077000:  # SOB
        t = pc - 2 * (op & 0o77)
        return 'SOB %s,%o' % (REG[(op >> 6) & 7], t), 2, [('br', t)], True
    if op & 0o177000 in (0o070000, 0o071000, 0o072000, 0o073000, 0o074000):
        name = {0o070000: 'MUL', 0o071000: 'DIV', 0o072000: 'ASH', 0o073000: 'ASHC', 0o074000: 'XOR'}[op & 0o177000]
        s, n, t = operand(img, (op >> 3) & 7, op & 7, pc)
        r = REG[(op >> 6) & 7]
        txt = ('XOR %s,%s' % (r, s)) if name == 'XOR' else ('%s %s,%s' % (name, s, r))
        return txt, 2 + 2 * n, ([('ref', t)] if t is not None else []), True
    if op & 0o177400 == 0o104000:
        e = op & 0o377
        return 'EMT %o\t; %s' % (e, EMT.get(e, '')), 2, [], e != 0o350
    if op & 0o177400 == 0o104400:
        return 'TRAP %o' % (op & 0o377), 2, [], True
    if op & 0o177700 == 0o006400:
        return 'MARK %o' % (op & 0o77), 2, [], False
    if op & 0o170000 == 0o170000:  # FP11
        opc, ac = (op >> 8) & 0o17, (op >> 6) & 3

        def fop(float_):
            if (op >> 3) & 7 == 0:
                return ('AC%d' if float_ else 'R%d') % (op & 7), 0, None
            return operand(img, (op >> 3) & 7, op & 7, pc)
        if opc == 0 and op & 0o300 == 0:
            name = {0o170000: 'CFCC', 0o170001: 'SETF', 0o170002: 'SETI', 0o170011: 'SETD', 0o170012: 'SETL'}.get(op)
            return (name, 2, [], True) if name else ('.WORD %06o' % op, 2, [], True)
        if opc in (0, 1):
            name = ((None, 'LDFPS', 'STFPS', 'STST'), ('CLRF', 'TSTF', 'ABSF', 'NEGF'))[opc][(op >> 6) & 3]
            d, n, t = fop(opc == 1)
            return '%s %s' % (name, d), 2 + 2 * n, ([('ref', t)] if t is not None else []), True
        name = {2: 'MULF', 3: 'MODF', 4: 'ADDF', 5: 'LDF', 6: 'SUBF', 7: 'CMPF', 8: 'STF', 9: 'DIVF', 10: 'STEXP',
                11: 'STCFI', 12: 'STCFD', 13: 'LDEXP', 14: 'LDCIF', 15: 'LDCFD'}[opc]
        d, n, t = fop(opc not in (10, 11, 13, 14))
        txt = ('%s AC%d,%s' % (name, ac, d)) if opc in (8, 10, 11, 12) else ('%s %s,AC%d' % (name, d, ac))
        return txt, 2 + 2 * n, ([('ref', t)] if t is not None else []), True
    if op & 0o177740 == 0o075000:  # FIS: B at (R), A at (R)+4, A op B replaces them
        name = ('FADD', 'FSUB', 'FMUL', 'FDIV')[(op >> 3) & 3]
        return '%s %s' % (name, REG[op & 7]), 2, [], True
    return '.WORD %06o' % op, 2, [], True


def trace(img, starts):
    code, labels, calls = {}, set(starts), set()
    todo = list(starts)
    while todo:
        a = todo.pop()
        while 0 <= a < len(img.d) - 1 and a not in code:
            txt, ln, tg, ft = decode(img, a)
            code[a] = (txt, ln)
            for kind, t in tg:
                if kind in ('br', 'jmp', 'call') and t is not None:
                    labels.add(t)
                    todo.append(t)
                    if kind == 'call': calls.add(t)
            if txt.startswith('.WORD') or txt == '???':
                break
            if not ft:
                break
            a += ln
    return code, labels, calls


if __name__ == '__main__':
    img = Image(open(sys.argv[1], 'rb').read())
    starts = [img.w(0o40)] + [int(x, 8) for x in sys.argv[2:]]
    code, labels, calls = trace(img, starts)
    prev = None
    for a in sorted(code):
        txt, ln = code[a]
        if prev is not None and a != prev:
            print('        ; ---- gap %o-%o' % (prev, a))
        lab = ('S%o:' % a) if a in calls else (('L%o:' % a) if a in labels else '')
        raw = ' '.join('%06o' % img.w(a + i) for i in range(0, ln, 2))
        print('%06o %-22s %-9s %s' % (a, raw, lab, txt))
        prev = a + ln
