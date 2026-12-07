#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""pdp1.py - a PDP-1, enough of it to run Spacewar! 3.1 from its paper tape.

The machine as DEC built it for MIT (no hardware multiply/divide: mus and dis are the step instructions): 4096 words
of 18 bits, ones' complement arithmetic, AC, IO, six program flags, six sense switches, the test word; the paper tape
reader (read-in mode, rpa, rpb), the Type 30 display (dpy, its completion pulse 50 us after the point), MIT's
spacewar control boxes (iot 11). The instructions follow open-simh's pdp1_cpu.c (Ea, ADD's -0 clean-up, SUB's
lack of one, the shifts' sign fill, the operate group's order). Time is counted in 5-microsecond memory cycles, as
the PDP-1 Handbook (F15, 1960) gives them: a memory-reference instruction takes two, one more for each indirect
level; jmp, jsp, law, the skips, shifts, operates and iots one; xct one plus the instruction it executes.

    m = PDP1(); m.read_in(load_tape(path)); m.run(until=lambda m: m.pc == 0o1444)
    python3 spacewar/tools/pdp1.py --dis      the tape's core as a listing, with the 3.1 listing's names
"""
import os
import sys

MASK = 0o777777
SIGN = 0o400000
CYCLE = 5                       # microseconds a memory cycle
DPY_TIME = 50                   # microseconds the Type 30 takes for a point, until its completion pulse


def load_tape(path):
    """The 18-bit words of a binary tape image: frames with the eighth hole (0200), three to a word."""
    data = open(path, 'rb').read()
    words, cur = [], []
    for b in data:
        if b & 0o200:
            cur.append(b & 0o77)
            if len(cur) == 3:
                words.append(cur[0] << 12 | cur[1] << 6 | cur[2])
                cur = []
    return words


def sc(ir):                     # shift count: the number of ones in the low nine bits
    return bin(ir & 0o777).count('1')


class Halt(Exception):
    pass


class PDP1:
    def __init__(self):
        self.m = [0] * 4096
        self.ac = self.io = self.pc = self.ov = 0
        self.pf = 0             # program flags, flag 1 = 040 ... flag 6 = 01, as the console shows them
        self.ss = 0             # sense switches, switch 1 = 040 ... switch 6 = 01
        self.tw = 0             # test word
        self.t = 0              # microseconds since the start
        self.tape = []
        self.tp = 0
        self.dpy_pulse = None   # the time of the display's completion pulse to come, or None
        self.points = []        # (x, y, intensity, time): x and y the top ten bits of AC and IO
        self.controls = lambda m: 0     # iot 11: the control boxes' word
        self.halted = False
        self.count = 0          # instructions executed

    # -- the paper tape
    def read_in(self, words):
        """Read-in mode: dio a, w pairs until a jmp, then the program it started runs on the rest of the tape."""
        self.tape, self.tp = words, 0
        while True:
            w = self.next_word()
            if w is None:
                raise Halt('tape ended in read-in mode')
            if w & 0o760000 == 0o320000:
                self.m[w & 0o7777] = self.next_word()
            elif w & 0o760000 == 0o600000:
                self.pc = w & 0o7777
                return

    def next_word(self):
        if self.tp >= len(self.tape):
            return None
        self.tp += 1
        return self.tape[self.tp - 1]

    # -- arithmetic as the hardware does it
    @staticmethod
    def add(a, b):
        s = a + b
        if s > MASK:
            s = (s + 1) & MASK
        return 0 if s == MASK else s

    def ea(self, ir):
        """The effective address; the extra cycles of the indirect levels counted."""
        ma = ir & 0o7777
        n = 0
        while ir & 0o10000:
            ir = self.m[ma]
            ma = ir & 0o7777
            n += 1
            if n > 64:
                raise Halt('indirect loop at %o' % self.pc)
        self.t += n * CYCLE
        return ma

    def step(self):
        ir = self.m[self.pc]
        self.pc = (self.pc + 1) & 0o7777
        self.count += 1
        self.execute(ir)

    def execute(self, ir):
        m = self.m
        op = ir >> 13
        if op in (0o01, 0o02, 0o03, 0o10, 0o11, 0o12, 0o13, 0o14, 0o15, 0o16, 0o20, 0o21, 0o22, 0o23, 0o24, 0o25,
                  0o26, 0o27):
            self.t += 2 * CYCLE
            a = self.ea(ir)
            v = m[a]
            if op == 0o01: self.ac &= v
            elif op == 0o02: self.ac |= v
            elif op == 0o03: self.ac ^= v
            elif op == 0o10: self.ac = v
            elif op == 0o11: self.io = v
            elif op == 0o12: m[a] = self.ac
            elif op == 0o13: m[a] = (v & 0o770000) | (self.ac & 0o7777)
            elif op == 0o14: m[a] = (self.ac & 0o770000) | (v & 0o7777)
            elif op == 0o15: m[a] = self.io
            elif op == 0o16: m[a] = 0
            elif op == 0o20:
                t = self.ac
                s = t + v
                if s > MASK:
                    s = (s + 1) & MASK
                if (~t ^ v) & (t ^ s) & SIGN:
                    self.ov = 1
                self.ac = 0 if s == MASK else s
            elif op == 0o21:
                t = self.ac ^ MASK
                s = t + v
                if s > MASK:
                    s = (s + 1) & MASK
                if (~t ^ v) & (t ^ s) & SIGN:
                    self.ov = 1
                self.ac = s ^ MASK
            elif op in (0o22, 0o23):            # idx, isp
                s = v + 1
                if s >= MASK:
                    s = (s + 1) & MASK
                m[a] = self.ac = s
                if op == 0o23 and not s & SIGN:
                    self.pc = (self.pc + 1) & 0o7777
            elif op == 0o24:
                if self.ac != v:
                    self.pc = (self.pc + 1) & 0o7777
            elif op == 0o25:
                if self.ac == v:
                    self.pc = (self.pc + 1) & 0o7777
            elif op == 0o26:                    # mus, the multiply step
                if self.io & 1:
                    s = self.ac + v
                    if s > MASK:
                        s = (s + 1) & MASK
                    self.ac = s
                self.io = (self.io >> 1) | ((self.ac & 1) << 17)
                self.ac >>= 1
            elif op == 0o27:                    # dis, the divide step
                t = self.ac >> 17
                self.ac = ((self.ac << 1) | (self.io >> 17)) & MASK
                self.io = ((self.io << 1) | (t ^ 1)) & MASK
                s = self.ac + (v ^ MASK) if self.io & 1 else self.ac + v + 1
                if s > MASK:
                    s = (s + 1) & MASK
                self.ac = 0 if s == MASK else s
        elif op == 0o04:                        # xct
            self.t += CYCLE
            a = self.ea(ir)
            self.execute(m[a])
        elif op == 0o07:                        # jda (with i), cal
            self.t += 2 * CYCLE
            a = ir & 0o7777 if ir & 0o10000 else 0o100
            m[a] = self.ac
            self.ac = self.pc | (self.ov << 17)
            self.pc = (a + 1) & 0o7777
        elif op == 0o30:                        # jmp
            self.t += CYCLE
            self.pc = self.ea(ir)
        elif op == 0o31:                        # jsp
            self.t += CYCLE
            a = self.ea(ir)
            self.ac = self.pc | (self.ov << 17)
            self.pc = a
        elif op == 0o34:                        # law
            self.t += CYCLE
            self.ac = (ir & 0o7777) ^ (MASK if ir & 0o10000 else 0)
        elif op == 0o32:                        # skips
            self.t += CYCLE
            v, f = (ir >> 3) & 7, ir & 7
            skip = ((ir & 0o2000 and not self.io & SIGN) or (ir & 0o1000 and self.ov == 0) or
                    (ir & 0o400 and self.ac & SIGN) or (ir & 0o200 and not self.ac & SIGN) or
                    (ir & 0o100 and self.ac == 0) or
                    (v and self.ss & (0o77 if v == 7 else 1 << (6 - v)) == 0) or
                    (f and self.pf & (0o77 if f == 7 else 1 << (6 - f)) == 0))
            if ir & 0o10000:
                skip = not skip
            if skip:
                self.pc = (self.pc + 1) & 0o7777
            if ir & 0o1000:
                self.ov = 0
        elif op == 0o33:                        # shifts and rotates
            self.t += CYCLE
            self.shift((ir >> 9) & 0o17, sc(ir))
        elif op == 0o37:                        # operate
            self.t += CYCLE
            if ir & 0o4000: self.io = 0
            if ir & 0o200: self.ac = 0
            if ir & 0o2000: self.ac |= self.tw
            if ir & 0o100: self.ac |= self.pc | (self.ov << 17)
            if ir & 0o1000: self.ac ^= MASK
            f = ir & 7
            bits = 0o77 if f == 7 else (1 << (6 - f) if f else 0)
            if ir & 0o10:
                self.pf |= bits
            else:
                self.pf &= ~bits
            if ir & 0o400:
                self.halted = True
                raise Halt('hlt at %o' % ((self.pc - 1) & 0o7777))
        elif op == 0o35:                        # iot
            self.t += CYCLE
            self.iot(ir)
        else:
            raise Halt('illegal instruction %06o at %o' % (ir, (self.pc - 1) & 0o7777))

    def shift(self, kind, n):
        ac, io = self.ac, self.io
        sa = MASK if ac & SIGN else 0
        si = MASK if io & SIGN else 0
        if kind == 0o01: ac = ((ac << n) | (ac >> (18 - n))) & MASK
        elif kind == 0o02: io = ((io << n) | (io >> (18 - n))) & MASK
        elif kind == 0o03:
            ac, io = ((ac << n) | (io >> (18 - n))) & MASK, ((io << n) | (ac >> (18 - n))) & MASK
        elif kind == 0o05: ac = (ac & SIGN) | ((ac << n) & 0o377777) | (sa >> (18 - n))
        elif kind == 0o06: io = (io & SIGN) | ((io << n) & 0o377777) | (si >> (18 - n))
        elif kind == 0o07:
            ac, io = (ac & SIGN) | ((ac << n) & 0o377777) | (io >> (18 - n)), \
                ((io << n) | (sa >> (18 - n))) & MASK
        elif kind == 0o11: ac = ((ac >> n) | (ac << (18 - n))) & MASK
        elif kind == 0o12: io = ((io >> n) | (io << (18 - n))) & MASK
        elif kind == 0o13:
            ac, io = ((ac >> n) | (io << (18 - n))) & MASK, ((io >> n) | (ac << (18 - n))) & MASK
        elif kind == 0o15: ac = ((ac >> n) | (sa << (18 - n))) & MASK
        elif kind == 0o16: io = ((io >> n) | (si << (18 - n))) & MASK
        elif kind == 0o17:
            ac, io = ((ac >> n) | (sa << (18 - n))) & MASK, ((io >> n) | (ac << (18 - n))) & MASK
        else:
            raise Halt('undefined shift %o' % kind)
        self.ac, self.io = ac, io

    def iot(self, ir):
        dev = ir & 0o77
        if ir & 0o10000 and dev == 0:           # ioh: wait for the completion pulse
            if self.dpy_pulse is None:
                raise Halt('ioh with no pulse to come, at %o' % ((self.pc - 1) & 0o7777))
            self.t = max(self.t, self.dpy_pulse)
            self.dpy_pulse = None
            return
        if dev == 0o02:                         # rpb: the next binary word into IO
            w = self.next_word()
            if w is None:
                raise Halt('tape ended')
            self.io = w
        elif dev == 0o07:                       # dpy
            self.points.append((self.ac >> 8, self.io >> 8, (ir >> 6) & 7, self.t))
            if ir & 0o4000:
                self.dpy_pulse = self.t + DPY_TIME
        elif dev == 0o11:                       # the control boxes
            self.io |= self.controls(self)
        elif dev in (0o04, 0o54, 0o55, 0o56):   # tyi, lsm, esm, cbs: nothing the game needs
            pass
        else:
            raise Halt('iot %06o at %o' % (ir, (self.pc - 1) & 0o7777))

    def run(self, until=None, limit=10 ** 8):
        for _ in range(limit):
            if until is not None and until(self):
                return
            self.step()
        raise Halt('instruction limit')


# the names of the 3.1 listing ("spacewar 3.1 24 sep 62"), where the tape has them; the variables (\\name) as
# Macro allotted them, 03223 on
NAMES = {'tno': 0o6, 'tvl': 0o7, 'rlt': 0o10, 'tlf': 0o11, 'foo': 0o12, 'maa': 0o13, 'sac': 0o14, 'str': 0o15,
         'me1': 0o16, 'me2': 0o17, 'ddd': 0o20, 'the': 0o21, 'mhs': 0o22, 'hd1': 0o23, 'hd2': 0o24, 'hd3': 0o25,
         'hr1': 0o26, 'hr2': 0o27, 'hur': 0o30, 'ran': 0o31, 'cwr': 0o40, 'sbf': 0o61, 'cos': 0o66, 'sin': 0o74,
         'si1': 0o100, 'si3': 0o105, 'csx': 0o142, 'si2': 0o143, 'imp': 0o156, 'im1': 0o160, 'mp2': 0o170,
         'mpy': 0o171, 'mp1': 0o200, 'mp3': 0o243, 'sqt': 0o246, 'sq3': 0o255, 'sqx': 0o260, 'sq1': 0o304,
         'sq2': 0o305, 'idv': 0o306, 'dvd': 0o315, 'dv1': 0o317, 'dv2': 0o334, 'dve': 0o376, 'ocs': 0o404,
         'ocz': 0o411, 'oc': 0o412, 'ock': 0o423, 'ocj': 0o432, 'ocg': 0o434, 'och': 0o435, 'oco': 0o446,
         'ocq': 0o447, 'ocp': 0o450, 'ocr': 0o451, 'ocx': 0o554, 'ocm': 0o555, 'ocn': 0o556, 'oc1': 0o557,
         'oce': 0o564, 'ocd': 0o573, 'oc2': 0o602, 'oc3': 0o610, 'oc4': 0o616, 'oc5': 0o624, 'oc6': 0o632,
         'oc9': 0o642, 'blp': 0o650, 'blx': 0o675, 'bpt': 0o676, 'bjm': 0o715, 'bds': 0o716, 'bpx': 0o1117,
         'bck': 0o1130, 'bcx': 0o1134, 'bcc': 0o1441, 'bkc': 0o1442, 'fpr': 0o1443, 'ml0': 0o1444, 'md1': 0o1530,
         'mdn': 0o1534, 'a1': 0o1556, 'a40': 0o1561, 'a': 0o1564, 'a5': 0o1576, 'a4': 0o1602, 'a6': 0o1613,
         'a2': 0o1621, 'a3': 0o1652, 'mg1': 0o1672, 'mg3': 0o1675, 'mg2': 0o1676, 'mg4': 0o1702, 'ml1': 0o1703,
         'mot': 0o1732, 'ml2': 0o1734, 'mx1': 0o1737, 'mx2': 0o1740, 'my1': 0o1747, 'my2': 0o1750, 'mb2': 0o1766,
         'ma1': 0o1772, 'ma2': 0o1773, 'mq2': 0o1774, 'mq4': 0o2003, 'mb1': 0o2006, 'mq1': 0o2011, 'mq3': 0o2045,
         'mex': 0o2052, 'ms1': 0o2075, 'mz1': 0o2100, 'msh': 0o2117, 'mi1': 0o2120, 'mxr': 0o2133, 'mst': 0o2134,
         'tcr': 0o2136, 'tc1': 0o2146, 'trc': 0o2167, 'hp1': 0o2170, 'hp4': 0o2233, 'hp2': 0o2245, 'hp3': 0o2246,
         'hp7': 0o2260, 'hp6': 0o2304, 'hp5': 0o2307, 'ss1': 0o2310, 'ss2': 0o2314, 'sr0': 0o2320, 'sc1': 0o2320,
         'mom': 0o2327, 'sr8': 0o2335, 'mth': 0o2343, 'bsg': 0o2430, 'sp1': 0o2464, 'sp2': 0o2467, 'sp5': 0o2530,
         'sq6': 0o2531, 'sq7': 0o2550, 'st2': 0o2562, 'sq9': 0o2574, 'mco': 0o2577, 'st1': 0o2613, 'sr1': 0o2615,
         'sr2': 0o2625, 'ss3': 0o2633, 'ss4': 0o2637, 'sr3': 0o2654, 'sr4': 0o2660, 'trf': 0o2663, 'sr6': 0o2664,
         'sr7': 0o2666, 'sr5': 0o2667, 'st3': 0o2713, 'srt': 0o2713, 'pof': 0o2714, 'po1': 0o2730, 'ot1': 0o2735,
         'ot2': 0o2752, '\\ssn': 0o3223, '\\scn': 0o3224, '\\sx1': 0o3225, '\\sy1': 0o3226, '\\occ': 0o3227,
         '\\oci': 0o3230, '\\scm': 0o3231, '\\ssm': 0o3232, '\\csm': 0o3233, '\\ssd': 0o3234, '\\ssc': 0o3235,
         '\\csn': 0o3236, '\\ssa': 0o3237, '\\ssi': 0o3240, '\\bx': 0o3241, '\\by': 0o3242, '\\mtc': 0o3243,
         '\\mdx': 0o3244, '\\mdy': 0o3245, '\\mfu': 0o3246, '\\mtr': 0o3247, '\\mh1': 0o3250, '\\mh2': 0o3251,
         '\\mh3': 0o3252, '\\mh4': 0o3253, '\\ntd': 0o3254, '\\1sc': 0o3255, '\\2sc': 0o3256, '\\cwg': 0o3257,
         '\\gct': 0o3260, '\\moc': 0o3261, '\\mt1': 0o3262, '\\mas': 0o3263, '\\mxc': 0o3264, '\\hpt': 0o3265,
         '\\scw': 0o3266, '\\sn': 0o3267, '\\t1': 0o3270, '\\t2': 0o3271, '\\cs': 0o3272, '\\stx': 0o3273,
         '\\sty': 0o3274, '\\src': 0o3275, 'mtb': 0o3476, 'nnn': 0o3772, '1j': 0o6077}

MEM = {0o01: 'and', 0o02: 'ior', 0o03: 'xor', 0o04: 'xct', 0o10: 'lac', 0o11: 'lio', 0o12: 'dac', 0o13: 'dap',
       0o14: 'dip', 0o15: 'dio', 0o16: 'dzm', 0o20: 'add', 0o21: 'sub', 0o22: 'idx', 0o23: 'isp', 0o24: 'sad',
       0o25: 'sas', 0o26: 'mus', 0o27: 'dis', 0o30: 'jmp', 0o31: 'jsp'}
SHIFTS = {1: 'ral', 2: 'ril', 3: 'rcl', 5: 'sal', 6: 'sil', 7: 'scl', 9: 'rar', 10: 'rir', 11: 'rcr', 13: 'sar',
          14: 'sir', 15: 'scr'}
IOTS = {0o730000: 'ioh', 0o730002: 'rpb', 0o720004: 'tyi', 0o720011: 'iot 11', 0o730007: 'dpy',
        0o724007: 'dpy-4000'}


def disassemble(w, names):
    """an instruction as the listing would write it, near enough"""
    op, i, a = w >> 13, ' i' if w & 0o10000 else '', w & 0o7777
    name = names.get(a, '%o' % a)
    if op in MEM:
        return '%s%s %s' % (MEM[op], i, name)
    if op == 0o07:
        return ('jda ' if w & 0o10000 else 'cal ') + name
    if op == 0o34:
        return 'law%s %o' % (i, a)
    if op == 0o33:
        return '%s %ds' % (SHIFTS.get((w >> 9) & 0o17, 'sft?'), sc(w))
    if op == 0o32:
        parts = [n for b, n in ((0o200, 'spa'), (0o400, 'sma'), (0o100, 'sza'), (0o2000, 'spi'), (0o1000, 'szo'))
                 if w & b]
        if w & 0o70:
            parts.append('szs %o0' % ((w >> 3) & 7))
        if w & 7:
            parts.append('szf %o' % (w & 7))
        return ' '.join(parts or ['skp']) + i
    if op == 0o37:
        parts = [n for b, n in ((0o4000, 'cli'), (0o200, 'cla'), (0o2000, 'lat'), (0o100, 'lap'), (0o1000, 'cma'),
                                (0o400, 'hlt')) if w & b]
        if w & 7:
            parts.append('%s %o' % ('stf' if w & 0o10 else 'clf', w & 7))
        return ' '.join(parts or ['opr'])
    if op == 0o35:
        if w in IOTS:
            return IOTS[w]
        if w & 0o77 == 0o07:
            return 'dpy%s, intensity %o' % ('' if w & 0o10000 else '-i' if not w & 0o4000 else '-4000', (w >> 6) & 7)
        return 'iot %06o' % w
    return '%06o' % w


def listing(core):
    """the core the tape loads, as a listing: address, word, name, instruction"""
    names = {v: k for k, v in NAMES.items()}
    out = []
    for a in range(0o3, 0o6077):
        w = core[a]
        if w == 0 and a not in names:
            continue
        out.append('%04o %06o %-6s %s' % (a, w, names.get(a, ''), disassemble(w, names)))
    return '\n'.join(out)


if __name__ == '__main__':
    args = [x for x in sys.argv[1:] if not x.startswith('-')]
    tape = args[0] if args else os.path.join(os.path.dirname(os.path.abspath(__file__)), 'spacewar3.1_24-sep-62.bin')
    m = PDP1()
    m.read_in(load_tape(tape))
    if '--dis' in sys.argv:
        m.run(until=lambda m: m.pc < 0o7000, limit=10 ** 6)
        print(listing(m.m))
    else:
        print('started at %o after %d words of %d' % (m.pc, m.tp, len(m.tape)))
