#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""rt11test.py - tests of rt11play.py's RT-11 calls, each a few PDP-11 instructions assembled here: what the
monitor returns, and that the stack is where the program expects it after the call.

usage: rt11test.py [-v]     (exit status 0 when every test passes)
"""
import os, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import rt11play as R

ORG, SP0 = 0o1000, 0o1000


class Term:
    """a terminal with no screen: keys from a list, output collected"""
    def __init__(self, keys=b''):
        self.keys, self.out, self.line = list(keys), bytearray(), []
    def ready(self): return bool(self.keys)
    def getkey(self): return self.keys.pop(0) if self.keys else None
    def getline_char(self):
        if not self.line:                  # RT-11 gives a line when it is ended
            if 0o15 not in self.keys:
                return None
            i = self.keys.index(0o15)
            self.line = self.keys[:i] + [0o15, 0o12]
            del self.keys[:i + 1]
        return self.line.pop(0)
    def put(self, b): self.out.append(b)
    def busy(self): return 0
    def flush(self, force=False): pass
    def close(self): pass


def image(code, data=()):
    """code: words at ORG; data: (address, words) pairs"""
    mem = bytearray(0o2000 + 2 * len(code) + 0o4000)
    def w(a, v):
        mem[a], mem[a + 1] = v & 0xff, (v >> 8) & 0xff
    w(0o40, ORG); w(0o42, SP0)
    for i, v in enumerate(code):
        w(ORG + 2 * i, v)
    for a, vs in data:
        for i, v in enumerate(vs):
            w(a + 2 * i, v)
    return bytes(mem)


def run(code, data=(), keys=b'', opts=None, steps=20000):
    term = Term(keys)
    m = R.Machine(image(code, data), term, 0, **(opts or {})) if opts else R.Machine(image(code, data), term, 0)
    try:
        for _ in range(steps):
            m.step()
    except R.Halt:
        pass
    return m, term


# a few instructions
def MOVI(v, reg): return [0o012700 | reg, v & 0xffff]          # MOV #v,Rn
def PUSHI(v): return [0o012746, v & 0xffff]                     # MOV #v,-(SP)
def MOVIM(v, a): return [0o012737, v & 0xffff, a]              # MOV #v,@#a
def STR(reg, a): return [0o010037 | reg << 6, a]               # MOV Rn,@#a
def STSP(a): return [0o010637, a]                              # MOV SP,@#a
def CLRM(a): return [0o005037, a]                              # CLR @#a
def ADCM(a): return [0o005537, a]                              # ADC @#a: the carry into a word
def EMT(n): return [0o104000 | n]
EXIT = EMT(0o350)

R50 = ' ABCDEFGHIJKLMNOPQRSTUVWXYZ$.%0123456789'
def rad50(s):
    s = s.ljust(3)
    return (R50.index(s[0]) * 40 + R50.index(s[1])) * 40 + R50.index(s[2])
def dblk(dev, name, ext):
    name = name.ljust(6)
    return [rad50(dev), rad50(name[:3]), rad50(name[3:]), rad50(ext)]

RES, CARRY, AREA, BUF, DB = 0o3000, 0o3002, 0o3100, 0o3200, 0o3600


def test_gtjb_8_words():
    """.GTJB without the job block (old format): 8 words, the word after them untouched"""
    code = MOVIM(0o125252, BUF + 16) + MOVI(AREA, 0) + EMT(0o375) + EXIT
    m, _ = run(code, [(AREA, [0o20 << 8, BUF, 0o4567])])
    return m.rw(BUF + 16) == 0o125252, 'word 9 of the buffer: %o' % m.rw(BUF + 16)


def test_gtjb_12_words():
    """.GTJB in V5's format (subcode 1) with a job block: 12 words"""
    code = MOVIM(0o125252, BUF + 22) + MOVI(AREA, 0) + EMT(0o375) + EXIT
    m, _ = run(code, [(AREA, [0o20 << 8 | 1, BUF, 0o177777])])
    return m.rw(BUF + 22) != 0o125252 and m.rw(BUF + 24) == 0, 'word 12: %o' % m.rw(BUF + 22)


def test_qset_pops():
    """.QSET: the queue's address is on the stack, the monitor takes it"""
    code = PUSHI(0o3400) + MOVI(4, 0) + EMT(0o353) + STSP(RES) + EXIT
    m, _ = run(code)
    return m.rw(RES) == SP0, 'SP after: %o' % m.rw(RES)


def test_dstatus():
    """.DSTATUS: R0 the device name, the 4-word answer's address on the stack (popped)"""
    code = CLRM(CARRY) + PUSHI(BUF) + MOVI(DB, 0) + EMT(0o342) + STSP(RES) + ADCM(CARRY) + EXIT
    m, _ = run(code, [(DB, [rad50('TT')]), (BUF, [0o177777] * 4)])
    return m.rw(RES) == SP0 and m.rw(CARRY) == 0 and m.rw(BUF) & 0o377 == 4, \
        'SP %o carry %o status %o' % (m.rw(RES), m.rw(CARRY), m.rw(BUF))


def test_fetch():
    """.FETCH: the load address on the stack (popped), R0 the first free address, here the same"""
    code = CLRM(CARRY) + PUSHI(0o5000) + MOVI(DB, 0) + EMT(0o343) + STSP(RES) + STR(0, RES + 4) + ADCM(CARRY) + EXIT
    m, _ = run(code, [(DB, [rad50('DK')])])
    return m.rw(RES) == SP0 and m.rw(RES + 4) == 0o5000 and m.rw(CARRY) == 0, \
        'SP %o R0 %o carry %o' % (m.rw(RES), m.rw(RES + 4), m.rw(CARRY))


def test_gtlin():
    """.GTLIN: the prompt printed, the line in the buffer (no CR LF), 4 words popped"""
    code = PUSHI(BUF) + PUSHI(1) + PUSHI(0o3700) + PUSHI(0) + EMT(0o345) + STSP(RES) + EXIT
    prompt = [ord('?') | ord(' ') << 8, 0o200]
    m, t = run(code, [(0o3700, prompt)], keys=b'ABC\r')
    got = bytes(m.mem[BUF:BUF + 4])
    return m.rw(RES) == SP0 and got == b'ABC\0' and t.out.startswith(b'? '), \
        'SP %o buffer %r out %r' % (m.rw(RES), got, bytes(t.out))


def test_csispc_string():
    """.CSISPC with a command string (DECUS C opens tt: so): the 39 words filled, the switch count pushed"""
    code = PUSHI(BUF) + PUSHI(0) + PUSHI(0o3700) + CLRM(CARRY) + EMT(0o345) + ADCM(CARRY) + STSP(RES) + EXIT
    text = b'out.lst=tt:,dk:game.dat\0'
    words = [text[i] | text[i + 1] << 8 for i in range(0, len(text), 2)]
    m, _ = run(code, [(0o3700, words), (BUF, [0o7777] * 39)])
    spec = [m.rw(BUF + 2 * i) for i in range(39)]
    want = [0] * 39
    want[0:4] = dblk('DK', 'OUT', 'LST')
    want[15:19] = dblk('TT', '', '')
    want[19:23] = dblk('DK', 'GAME', 'DAT')
    return (m.rw(CARRY) == 0 and m.rw(RES) == SP0 - 2 and m.rw(SP0 - 2) == 0 and spec == want,
            'carry %o SP %o count %o spec %s' % (m.rw(CARRY), m.rw(RES), m.rw(SP0 - 2),
                                                 ' '.join('%o' % w for w in spec)))


def test_gval_monitor_start():
    """.GVAL of offset 0 is the monitor's first word, an instruction, never 0 (DECUS C reads its command
    line with .GTLIN only then)"""
    code = MOVI(AREA, 0) + EMT(0o375) + STR(0, RES) + EXIT
    m, _ = run(code, [(AREA, [0o34 << 8, 0])])
    return m.rw(RES) != 0, 'got %o' % m.rw(RES)


def test_sj_ttyin():
    """--sj: .TTYIN with no key returns at once with the carry set (the SJ monitor), whatever the JSW"""
    code = CLRM(CARRY) + EMT(0o340) + ADCM(CARRY) + EXIT
    m, _ = run(code, opts={'sj': True}, steps=200)
    return m.rw(CARRY) == 1, 'carry %o, ended %s' % (m.rw(CARRY), m.r[7] >= ORG + 2 * len(code) - 2)


def test_files():
    """.ENTER, .WRITW, .CLOSE, .LOOKUP, .READW of a file in the program's directory"""
    d = tempfile.mkdtemp()
    code = (MOVI(AREA, 0) + EMT(0o375)            # .ENTER chan 0
            + MOVI(AREA + 0o20, 0) + EMT(0o375)   # .WRITW block 0
            + MOVI(0o6 << 8, 0) + EMT(0o374)      # .CLOSE
            + MOVI(AREA + 0o40, 0) + EMT(0o375)   # .LOOKUP chan 1
            + STR(0, RES)                         # its size
            + CLRM(CARRY) + MOVI(AREA + 0o60, 0) + EMT(0o375)   # .READW chan 1 into BUF+0o200
            + ADCM(CARRY) + EXIT)
    data = [(AREA, [0o2 << 8, DB, 1]), (AREA + 0o20, [0o11 << 8, 0, BUF, 4, 0]),
            (AREA + 0o40, [0o1 << 8 | 1, DB]), (AREA + 0o60, [0o10 << 8 | 1, 0, BUF + 0o200, 4, 0]),
            (DB, dblk('DK', 'TEST', 'DAT')), (BUF, [0o1111, 0o2222, 0o3333, 0o4444])]
    m, _ = run(code, data, opts={'files': d})
    ok = os.path.exists(os.path.join(d, 'TEST.DAT')) and m.rw(RES) == 1 and m.rw(CARRY) == 0 and \
        [m.rw(BUF + 0o200 + 2 * i) for i in range(4)] == [0o1111, 0o2222, 0o3333, 0o4444]
    return ok, 'files %s size %o carry %o read %s' % (os.listdir(d), m.rw(RES), m.rw(CARRY),
                                                       [oct(m.rw(BUF + 0o200 + 2 * i)) for i in range(4)])


def test_lookup_missing():
    """.LOOKUP of a file that is not there: carry set, error 1 in byte 52"""
    d = tempfile.mkdtemp()
    code = CLRM(CARRY) + MOVI(AREA, 0) + EMT(0o375) + ADCM(CARRY) + EXIT
    m, _ = run(code, [(AREA, [0o1 << 8, DB]), (DB, dblk('DK', 'NONE', 'DAT'))], opts={'files': d})
    return m.rw(CARRY) == 1 and m.rb(0o52) == 1, 'carry %o error %o' % (m.rw(CARRY), m.rb(0o52))


def test_scca():
    """.SCCA (ctrl-c intercepted by the program): no error"""
    code = CLRM(CARRY) + MOVI(AREA, 0) + EMT(0o375) + ADCM(CARRY) + EXIT
    m, _ = run(code, [(AREA, [0o35 << 8, 0o3500])])
    return m.rw(CARRY) == 0, 'carry %o' % m.rw(CARRY)


def test_old_close_and_wait():
    """version 1 .CLOSE (EMT 160+chan) and .WAIT (EMT 240+chan) on an open channel: no error"""
    d = tempfile.mkdtemp()
    open(os.path.join(d, 'TEST.DAT'), 'wb').write(bytes(512))
    code = (MOVI(AREA, 0) + EMT(0o375) + CLRM(CARRY) + EMT(0o242) + ADCM(CARRY) + EMT(0o162) + ADCM(CARRY) + EXIT)
    m, _ = run(code, [(AREA, [0o1 << 8 | 2, DB]), (DB, dblk('DK', 'TEST', 'DAT'))], opts={'files': d})
    return m.rw(CARRY) == 0, 'carry %o' % m.rw(CARRY)


def test_console_registers():
    """the monitor's fixed offsets 304-312 hold the console's registers (Pajitnov's TETRIS of 1985 writes to them)"""
    code = [0o013700, 0o54, 0o016001, 0o310] + STR(1, RES) + EXIT       # MOV @#54,R0; MOV 310(R0),R1
    m, _ = run(code)
    return m.rw(RES) == 0o177564, 'TTPS %o' % m.rw(RES)


def test_own_keyboard_handler():
    """a handler of its own in vector 60 gets the keys after WAIT, with no interrupt enable set (WALL)"""
    H = 0o2400
    code = MOVIM(H, 0o60) + CLRM(0o62) + CLRM(RES) + [0o000001] + EXIT     # WAIT
    m, _ = run(code, [(H, [0o113737, 0o177562, RES, 0o000002])], keys=b'A')  # MOVB @#177562,@#RES; RTI
    return m.rw(RES) == 0o101, 'key %o' % m.rw(RES)


def test_keyboard_interrupts_disabled():
    """a handler of its own, the keyboard's interrupts disabled (XONIX does so): it polls, no interrupt comes"""
    H = 0o2400
    code = (MOVIM(H, 0o60) + CLRM(0o62) + [0o042737, 0o100, 0o177560] + CLRM(RES)    # BIC #100,@#177560
            + [0o000001] + EXIT)
    m, term = run(code, [(H, [0o113737, 0o177562, RES, 0o000002])], keys=b'A')
    return m.rw(RES) == 0 and term.keys == [0o101], 'key %o, left %r' % (m.rw(RES), term.keys)


# ---------------------------------------------------------------------- FP11 (ADVENT's FORTRAN IV uses it inline)
F1, F2, F3 = 0o2400, 0o2410, 0o2420       # operands in memory, 4 words each


def fp(code, data=()):
    m, _ = run(code + EXIT, data, opts={'fpu': True})
    return m


def words(m, a, n):
    return [m.rw(a + 2 * i) for i in range(n)]


def test_fp_int_float_int():
    """LDCIF, MULF, ADDF, DIVF, STCFI in F mode: (7 x 3 + 5) / 2 = 13"""
    code = (MOVI(7, 0) + MOVI(3, 1) + MOVI(5, 2) + MOVI(2, 3)
            + [0o177000, 0o177101, 0o171001, 0o177102, 0o172001,   # LDCIF R0,AC0; LDCIF R1,AC1; MULF AC1,AC0; ...
               0o177103, 0o174401, 0o175400] + STR(0, RES))         # LDCIF R3,AC1; DIVF AC1,AC0; STCFI AC0,R0
    m = fp(code)
    return m.rw(RES) == 13, 'result %d' % m.rw(RES)


def test_fp_patterns():
    """STF in F and D: 10.0 is 041040 0 (0 0); 1/3 rounded in both"""
    code = (MOVI(10, 0) + [0o177000, 0o174037, F1]                  # LDCIF R0,AC0; STF AC0,@#F1
            + MOVI(1, 0) + MOVI(3, 1) + [0o177000, 0o177101, 0o174401, 0o174037, F2]   # 1/3 F
            + [0o170011] + [0o177000, 0o177101, 0o174401, 0o174037, F3])               # SETD; 1/3 D
    m = fp(code)
    got = words(m, F1, 2) + words(m, F2, 2) + words(m, F3, 4)
    want = [0o041040, 0, 0o037652, 0o125253, 0o037652, 0o125252, 0o125252, 0o125253]
    return got == want, ' '.join('%06o' % w for w in got)


def test_fp_chop():
    """FT=1: 1/3 chopped"""
    code = [0o170127, 0o40] + MOVI(1, 0) + MOVI(3, 1) + [0o177000, 0o177101, 0o174401, 0o174037, F1]  # LDFPS #40
    m = fp(code)
    return words(m, F1, 2) == [0o037652, 0o125252], ' '.join('%06o' % w for w in words(m, F1, 2))


def test_fp_immediate_cmpf_cfcc():
    """LDF #040200 (one word: 1.0); CMPF #040300 (1.5) - src > AC: N=0 Z=0; CFCC copies them"""
    code = CLRM(RES) + [0o172427, 0o040200, 0o173427, 0o040300, 0o170000,   # LDF #1.0,AC0; CMPF #1.5,AC0; CFCC
                        0o001002, 0o005237, RES,                              # BNE: Z=0 skips INC @#RES
                        0o100002, 0o005237, RES + 2]                          # BPL: N=0 skips INC @#RES+2
    m = fp(code)
    return m.rw(RES) == 0 and m.rw(RES + 2) == 0 and m.fps & 0o17 == 0, 'RES %o fps %o' % (m.rw(RES), m.fps)


def test_fp_modf():
    """MODF: 2.5 x 3 = 7.5 -> AC1 7, AC0 0.5"""
    code = (MOVI(5, 0) + MOVI(2, 1) + MOVI(3, 2) + [0o177000, 0o177101, 0o174401, 0o177202, 0o171402]
            + [0o174037, F1, 0o174137, F2])                        # STF AC0,@#F1; STF AC1,@#F2
    m = fp(code)
    got = words(m, F1, 2) + words(m, F2, 2)
    return got == [0o040000, 0, 0o040740, 0], ' '.join('%06o' % w for w in got)


def test_fp_double_exact():
    """SETD: 2^40 + 1 survives (56 bits), in F mode it would not"""
    code = ([0o170011, 0o170012] + MOVI(0o400, 0) + MOVI(1, 1)     # SETD SETL; 2^40 + 1 as a long: 000400 000001
            + STR(0, F1) + STR(1, F1 + 2) + [0o177037, F1]              # LDCIF @#F1,AC0 (long)
            + [0o175437, F2])                                           # STCFI AC0,@#F2 (long)
    m = fp(code)
    return words(m, F2, 2) == [0o400, 1], ' '.join('%06o' % w for w in words(m, F2, 2))


def test_fp_ldexp_stexp():
    """LDEXP #3 on 1.0 (0.5 x 2^1): 0.5 x 2^3 = 4.0; STEXP gives 3"""
    code = [0o172427, 0o040200, 0o176427, 3, 0o174037, F1, 0o175000 | 0o37, F2]
    m = fp(code)
    return words(m, F1, 2) == [0o040600, 0] and m.rw(F2) == 3, '%s %o' % (words(m, F1, 2), m.rw(F2))


def test_fp_convert():
    """LDCFD (F mode: a D operand rounded) and STCFD (F mode: stored as D)"""
    code = [0o177437, F1, 0o176037, F2]
    m = fp(code, [(F1, [0o037652, 0o125252, 0o125252, 0o125253])])
    got = words(m, F2, 4)
    return got == [0o037652, 0o125253, 0, 0], ' '.join('%06o' % w for w in got)


def test_fp_divide_by_zero_traps():
    """DIVF by 0 traps to 244"""
    H = 0o2600
    code = MOVIM(H, 0o244) + CLRM(0o246) + CLRM(RES) + [0o170400, 0o174400 | 0o1] + EXIT   # CLRF AC0; DIVF AC1,AC0
    m, _ = run(code, [(H, [0o005237, RES] + EXIT)], opts={'fpu': True})
    return m.rw(RES) == 1 and m.fec == 4, 'RES %o fec %d' % (m.rw(RES), m.fec)


def test_fp_absent():
    """without fpu=True an FP11 instruction traps to 10, as on a DVK (to the program's .TRPSET handler)"""
    H = 0o2600
    code = MOVI(AREA, 0) + EMT(0o375) + CLRM(RES) + [0o170011] + EXIT     # .TRPSET; SETD
    m, _ = run(code, [(AREA, [3 << 8, H]), (H, [0o005237, RES] + EXIT)])
    return m.rw(RES) == 1, 'RES %o' % m.rw(RES)


TESTS = [v for k, v in sorted(globals().items()) if k.startswith('test_')]

if __name__ == '__main__':
    bad = 0
    for t in TESTS:
        try:
            ok, why = t()
        except Exception as e:
            ok, why = False, '%s: %s' % (type(e).__name__, e)
        bad += not ok
        print('%s %-24s %s' % ('ok  ' if ok else 'FAIL', t.__name__[5:], '' if ok and '-v' not in sys.argv else why))
    print('%d of %d failed' % (bad, len(TESTS)) if bad else 'all %d passed' % len(TESTS))
    sys.exit(1 if bad else 0)
