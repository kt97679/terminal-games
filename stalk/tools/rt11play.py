#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""rt11play - plays an RT-11 program (.SAV) for soviet PDP-11 clones in a modern terminal.

A small PDP-11 (with the EIS and FIS instructions, and the FP11 floating point
processor, exact) runs the program. The
RT-11 calls a game needs are done here (terminal input and output, exit,
memory top, time), and the 15IE-00-013 terminal (VT52 codes, KOI-7 with SO/SI
for Cyrillic) is translated to a UTF-8 terminal.

usage: rt11play.py [--baud N] [--ips N] [--log file] [--latin] [--koi8] [--sj] [--dir DIR] [--fpu] program.sav

  --baud N  speed of the terminal line: output is shown at this speed, as on
            the real terminal (default 4800, 0 - as fast as possible)
  --ips N   instructions per second of the emulated processor (default 500000,
            about a DVK; 0 - as fast as possible)
  --log f   write everything the program sends to the terminal to file f
  --latin   show codes 140-176 as small Latin letters, as the 15IE-00-013 did in
            its Latin set (by default they are capital Cyrillic letters, KOI-7 N2)
  --koi8    show codes 300-377 as KOI-8 Cyrillic letters, for programs written for
            an 8-bit terminal (the 15IE-00-013 had 7 bits)
  --sj      the keyboard as RT-11's SJ monitor had it: .TTYIN returns at once,
            with the carry set, when no key is waiting (games that count their
            polls or poll in a loop of their own need it)
  --dir DIR the program's files (.LOOKUP, .ENTER, .READ, .WRITE) are files of DIR;
            without it the program has none. TT: and Fortran's numbered units are
            the terminal
  --fpu     an FP11 floating point processor (the DVK had none; FORTRAN IV
            programs compiled for it need one: ADVENT)

Keys: as on a KOI-7 N2 keyboard, Latin letters are sent as capitals (a and A
are both A) and Cyrillic letters as the codes 140-176 (а is the code of Latin
a, ч of ~). With --latin, keys are sent as they are typed. Cursor keys send
8 2 4 6, Home End PgUp PgDn send 7 1 9 3 (the numeric keypad works too).
Ctrl-C twice ends the program, as in RT-11. The terminal should be UTF-8 and
at least 80x24.
"""
import io, math, os, select, sys, termios, time
from fractions import Fraction

RAM_TOP = 0o140000      # programs get memory up to here
RMON = 0o140000         # a resident monitor table for programs that look at it (@#54)
IO = 0o160000           # I/O page


R50 = ' ABCDEFGHIJKLMNOPQRSTUVWXYZ$.%0123456789'


def rad50(w):
    return R50[w // 1600 % 40] + R50[w // 40 % 40] + R50[w % 40]


class Trap(Exception):
    def __init__(self, vector):
        self.vector = vector


class Halt(Exception):
    pass


class Exit(Halt):
    pass


class Terminal:
    """The 15IE-00-013 terminal on a modern one: VT52 codes and KOI-7 in, ANSI and UTF-8 out."""

    def __init__(self, baud, log, latin=False, koi8=False):
        self.latin = latin          # show codes 140-176 as small Latin letters (15IE-00-013 Latin set)
        self.koi8 = koi8            # show codes 300-377 as KOI-8 Cyrillic letters (an 8-bit terminal)
        self.n2_keys = not latin    # Latin letters are sent as capitals, Cyrillic ones as codes 140-176
        self.fin, self.fout = sys.stdin.fileno(), sys.stdout.fileno()
        self.saved = termios.tcgetattr(self.fin)
        mode = termios.tcgetattr(self.fin)
        mode[0] &= ~(termios.ICRNL | termios.IXON | termios.ISTRIP | termios.INLCR | termios.IGNCR)
        mode[1] &= ~termios.OPOST
        mode[3] &= ~(termios.ECHO | termios.ICANON | termios.ISIG | termios.IEXTEN)
        mode[6][termios.VMIN], mode[6][termios.VTIME] = 1, 0
        termios.tcsetattr(self.fin, termios.TCSAFLUSH, mode)
        self.keys = []              # KOI-7 codes waiting to be read
        self.raw_in = b''
        self.ctrl_c = 0
        self.so = False             # Cyrillic (SO) or Latin (SI)
        self.esc = 0                # state of an escape sequence
        self.row = 0
        self.char_time = 10.0 / baud if baud else 0.0
        self.line_free = 0.0        # when the line has sent everything given to it
        self.pending = []           # (time to show, text)
        self.log = open(log, 'ab') if log else None
        self.line = []              # line mode input (RT-11 echoes and edits the line)
        self.line_ready = []

    def close(self):
        self.flush(force=True)
        os.write(self.fout, b'\x1b[0m\x1b[24;1H\r\n')
        termios.tcsetattr(self.fin, termios.TCSAFLUSH, self.saved)

    # ------------------------------------------------------------------ output
    def put(self, b):
        """character from the program"""
        if self.log:
            self.log.write(bytes([b]))
        if getattr(self, 'koi8', False) and b >= 0o300 and not self.esc:
            s = bytes([b]).decode('koi8-r')
        else:
            s = self.translate(b & 0x7f)
        now = time.time()
        if self.char_time:
            self.line_free = max(self.line_free, now) + self.char_time
            self.pending.append((self.line_free, s))
        elif s:
            self.pending.append((0, s))
        if len(self.pending) > 512:
            self.flush()

    def busy(self):
        """seconds the output still needs, the program waits when the RT-11 buffer (64 chars) is full"""
        return self.line_free - time.time() - 64 * self.char_time

    def flush(self, force=False):
        now = time.time()
        out, i = [], 0
        for i, (t, s) in enumerate(self.pending):
            if t > now and not force:
                break
            out.append(s)
        else:
            i = len(self.pending)
        del self.pending[:i]
        if out:
            os.write(self.fout, ''.join(out).encode('utf-8'))

    def translate(self, b):
        if self.esc == 1:
            self.esc = 0
            if b == 0x59:                    # Y row column
                self.esc = 2
                return ''
            return {0x41: '\x1b[A', 0x42: '\x1b[B', 0x43: '\x1b[C', 0x44: '\x1b[D', 0x48: '\x1b[H',
                    0x4a: '\x1b[J', 0x4b: '\x1b[K', 0x49: '\x1bM'}.get(b, '')
        if self.esc == 2:
            self.row, self.esc = b - 32, 3
            return ''
        if self.esc == 3:
            self.esc = 0
            return '\x1b[%d;%dH' % (min(max(self.row, 0), 23) + 1, min(max(b - 32, 0), 79) + 1)
        if b == 0x1b:
            self.esc = 1
            return ''
        if b == 0x0e:
            self.so = True
            return ''
        if b == 0x0f:
            self.so = False
            return ''
        if b in (0x07, 0x08, 0x09, 0x0a, 0x0d):
            return chr(b)
        if b < 0x20:
            return ''
        if b == 0x7f:
            return 'Ъ' if self.so else '█'   # Ъ in the Cyrillic set, a block in the Latin one
        if b >= 0x60 and not self.latin or self.so and b >= 0x40:
            # KOI-7 N2: codes 140-176 are capital Cyrillic letters; after SO 100-136 are small ones
            return bytes([b | 0x80]).decode('koi8-r')
        return chr(b)

    # ------------------------------------------------------------------ input
    KEYS = {b'\x1b[A': b'8', b'\x1b[B': b'2', b'\x1b[C': b'6', b'\x1b[D': b'4',
            b'\x1bOA': b'8', b'\x1bOB': b'2', b'\x1bOC': b'6', b'\x1bOD': b'4',
            b'\x1b[H': b'7', b'\x1b[F': b'1', b'\x1b[1~': b'7', b'\x1b[4~': b'1',
            b'\x1b[5~': b'9', b'\x1b[6~': b'3', b'\x1bOH': b'7', b'\x1bOF': b'1', b'\x1b[E': b'5', b'\x1bOE': b'5'}

    def poll(self):
        while select.select([self.fin], [], [], 0)[0]:
            data = os.read(self.fin, 256)
            if not data:
                raise Halt()
            self.raw_in += data
        data, self.raw_in = self.raw_in, b''
        i = 0
        while i < len(data):
            if data[i] == 0x1b:
                for seq, key in self.KEYS.items():
                    if data.startswith(seq, i):
                        self.key(key[0])
                        i += len(seq)
                        break
                else:
                    if i + 1 == len(data) or data[i + 1] in b'[O' and i + 2 == len(data):
                        self.raw_in = data[i:]   # rest of the sequence comes later
                        break
                    self.key(0x1b)
                    i += 1
                continue
            if data[i] >= 0xc0:              # UTF-8: Cyrillic letters are sent as KOI-7
                n = 2 if data[i] < 0xe0 else 3 if data[i] < 0xf0 else 4
                if i + n > len(data):
                    self.raw_in = data[i:]
                    break
                ch = data[i:i + n].decode('utf-8', 'replace')
                try:  # a Cyrillic letter is sent the way the KOI-7 N2 keyboard sent it: codes 140-176
                    self.key(ch.upper().encode('koi8-r')[0] & 0x7f)
                except UnicodeEncodeError:
                    pass
                i += n
                continue
            b = data[i] & 0x7f
            if self.n2_keys and 0x61 <= b <= 0x7a:
                b -= 0x20                    # KOI-7 N2 keyboards have no small Latin letters
            self.key(b)
            i += 1

    def key(self, b):
        if b == 3:
            self.ctrl_c += 1
            if self.ctrl_c >= 2:
                raise Halt()
        else:
            self.ctrl_c = 0
        self.keys.append(b)

    def ready(self):
        self.poll()
        return bool(self.keys)

    def getkey(self):
        self.poll()
        return self.keys.pop(0) if self.keys else None

    def getline_char(self):
        """RT-11 line mode: the line is echoed and can be edited, the program gets it with CR LF"""
        while not self.line_ready:
            k = self.getkey()
            if k is None:
                return None
            if k in (0x0d, 0x0a):
                self.line_ready = self.line + [0x0d, 0x0a]
                self.line = []
                self.put(0x0d)
                self.put(0x0a)
            elif k in (0x7f, 0x08):
                if self.line:
                    self.line.pop()
                    for c in (0x08, 0x20, 0x08):
                        self.put(c)
            elif k == 0x15:                  # ctrl-u
                self.line = []
                self.put(0x0d)
                self.put(0x0a)
            else:
                self.line.append(k)
                self.put(k)
        return self.line_ready.pop(0)


def dec_to_float(hi, lo):
    """DEC F_floating (sign, 8-bit exponent excess 128, 24-bit fraction 0.1f with hidden bit)"""
    exp = (hi >> 7) & 0xff
    if exp == 0:
        return 0.0
    frac = ((hi & 0x7f) | 0x80) << 16 | lo
    return (-1 if hi & 0x8000 else 1) * frac / float(1 << 24) * 2.0 ** (exp - 128)


def float_to_dec(x):
    """returns (hi, lo, error) where error is 'overflow' or 'underflow' or None; the fraction is truncated"""
    if x == 0:
        return 0, 0, None
    m, e = math.frexp(abs(x))
    exp = e + 128
    if exp > 255:
        return 0, 0, 'overflow'
    if exp <= 0:
        return 0, 0, 'underflow'
    frac = int(m * (1 << 24))
    return (0x8000 if x < 0 else 0) | exp << 7 | (frac >> 16) & 0x7f, frac & 0xffff, None


class Machine:
    def __init__(self, image, term, ips, sj=False, files=None, fpu=False):
        self.mem = bytearray(65536)
        self.mem[:min(len(image), RAM_TOP)] = image[:RAM_TOP]   # (an overlaid program is longer: its overlays stay in the file)
        self.term = term
        self.r = [0] * 8
        self.n = self.z = self.v = self.c = 0
        self.pri = 0
        w = lambda a: self.mem[a] | self.mem[a + 1] << 8
        self.r[7], self.r[6] = w(0o40), w(0o42)
        self.ww(0o54, RMON)                  # pointer to the resident monitor
        self.ww(RMON, 0o137)                 # it begins with an instruction (JMP @#), as RT-11's does
        self.ww(RMON + 2, RMON + 0o1000)
        self.ww(RMON + 0o276, 0o2405)        # RT-11 version 5, release 5
        self.ww(RMON + 0o300, 0o100040)      # configuration: clock present, 50 Hz
        for i in range(4):                   # the console's registers, for programs that drive it themselves
            self.ww(RMON + 0o304 + 2 * i, 0o177560 + 2 * i)
        self.trpset = 0
        self.fpu = fpu                       # an FP11 there (the DVK had none: its instructions trap to 10)
        self.ac, self.fps, self.fec, self.fea = [0] * 6, 0, 0, 0   # FP11: accumulators (64-bit patterns), status
        self.sj = sj                         # .TTYIN as under the SJ monitor: never waits
        self.files = files                   # the directory of the program's files, or None
        self.chan = {0o17: ('file', io.BytesIO(image))}   # open channels: number -> (kind, file object); RT-11
                                             # leaves 17 open on the program's own file (its overlays are read so)
        self.ips = ips
        self.count = 0
        self.t0 = time.time()
        self.rcsr, self.xcsr = 0o100, 0o200  # RT-11 leaves the keyboard's interrupts enabled,
        self.lks = 0o300                     # and the clock's
        self.rbuf = 0
        self.tick = time.time()
        self.idle = 0
        dbg = os.environ.get('RT11PLAY_DEBUG')
        self.debug = open(dbg, 'w') if dbg else None
        self.prof = {}

    # ------------------------------------------------------------------ memory
    def rw(self, a):
        if a & 1:
            raise Trap(4)
        if a >= IO:
            return self.io_read(a)
        m = self.mem
        return m[a] | m[a + 1] << 8

    def ww(self, a, v):
        if a & 1:
            raise Trap(4)
        if a >= IO:
            self.io_write(a, v & 0xffff)
            return
        self.mem[a] = v & 0xff
        self.mem[a + 1] = (v >> 8) & 0xff

    def rb(self, a):
        if a >= IO:
            v = self.io_read(a & 0xfffe)
            return (v >> 8) & 0xff if a & 1 else v & 0xff
        return self.mem[a]

    def wb(self, a, v):
        if a >= IO:
            if a & 1:
                self.io_write(a & 0xfffe, (self.io_read(a & 0xfffe) & 0xff) | (v & 0xff) << 8)
            else:
                self.io_write(a, (self.io_read(a) & 0xff00) | (v & 0xff))
            return
        self.mem[a] = v & 0xff

    def io_read(self, a):
        if a == 0o177560:
            return (0o200 if self.term.ready() else 0) | (self.rcsr & 0o100)
        if a == 0o177562:
            k = self.term.getkey()
            if k is not None:
                self.rbuf = k
            return self.rbuf
        if a == 0o177564:
            return (0o200 if self.term.busy() <= 0 else 0) | (self.xcsr & 0o100)
        if a == 0o177566:
            return 0
        if a == 0o177546:
            self.clock()
            return self.lks
        if a == 0o177776:
            return self.psw
        raise Trap(4)

    def io_write(self, a, v):
        if a == 0o177560:
            self.rcsr = v & 0o100
        elif a == 0o177564:
            self.xcsr = v & 0o100
        elif a == 0o177566:
            self.term.put(v & 0xff)
        elif a == 0o177546:
            self.lks = (self.lks & 0o200 & v) | (v & 0o100)
        elif a == 0o177776:
            self.psw = v
        elif a != 0o177562:
            raise Trap(4)

    def clock(self):
        now = time.time()
        if now - self.tick >= 0.02:          # 50 Hz line clock
            self.tick = now
            self.lks |= 0o200
            return True
        return False

    @property
    def psw(self):
        return self.pri << 5 | self.n << 3 | self.z << 2 | self.v << 1 | self.c

    @psw.setter
    def psw(self, v):
        self.pri, self.n, self.z, self.v, self.c = (v >> 5) & 7, (v >> 3) & 1, (v >> 2) & 1, (v >> 1) & 1, v & 1

    # ------------------------------------------------------------------ operands
    def ea(self, mode, reg, byte):
        r = self.r
        if mode == 0:
            return -1 - reg
        if mode == 1:
            return r[reg]
        if mode == 2:
            a = r[reg]
            r[reg] = (a + (1 if byte and reg < 6 else 2)) & 0xffff
            return a
        if mode == 3:
            a = r[reg]
            r[reg] = (a + 2) & 0xffff
            return self.rw(a)
        if mode == 4:
            a = (r[reg] - (1 if byte and reg < 6 else 2)) & 0xffff
            r[reg] = a
            return a
        if mode == 5:
            a = (r[reg] - 2) & 0xffff
            r[reg] = a
            return self.rw(a)
        x = self.rw(r[7])
        r[7] = (r[7] + 2) & 0xffff
        a = (x + r[reg]) & 0xffff
        return a if mode == 6 else self.rw(a)

    def get(self, a, byte):
        if a < 0:
            v = self.r[-1 - a]
            return v & 0xff if byte else v
        return self.rb(a) if byte else self.rw(a)

    def put(self, a, v, byte):
        if a < 0:
            i = -1 - a
            self.r[i] = (self.r[i] & 0xff00) | (v & 0xff) if byte else v & 0xffff
        elif byte:
            self.wb(a, v)
        else:
            self.ww(a, v)

    def push(self, v):
        self.r[6] = (self.r[6] - 2) & 0xffff
        self.ww(self.r[6], v)

    def pop(self):
        v = self.rw(self.r[6])
        self.r[6] = (self.r[6] + 2) & 0xffff
        return v

    def trap(self, vector):
        psw = self.psw
        self.push(psw)
        self.push(self.r[7])
        self.r[7] = self.rw(vector)
        self.psw = self.rw(vector + 2)

    # ------------------------------------------------------------------ RT-11
    def emt(self, code):
        r = self.r
        if self.debug:
            blk = ' '.join(f'{self.rw(r[0] + i):06o}' for i in range(0, 12, 2)) if code == 0o375 else ''
            self.debug.write(f'{self.count:9d} pc {r[7] - 2:06o} EMT {code:o} r0 {r[0]:06o} jsw {self.rw(0o44):06o} {blk}\n')
        if code == 0o340:                    # .TTYIN
            jsw = self.rw(0o44) | (0o100 if self.sj else 0)
            k = self.term.getkey() if jsw & 0o10000 else self.term.getline_char()
            if k is None:
                if jsw & 0o100:              # no wait: carry set
                    self.c = 1
                    self.count += 111        # RT-11 V5.3 SJ's own code for it: 111 instructions
                    self.wait_input(blocked=False)
                    return
                while k is None:             # wait for a key
                    self.wait_input()
                    k = self.term.getkey() if jsw & 0o10000 else self.term.getline_char()
            r[0] = k
            self.c = 0
        elif code == 0o341:                  # .TTYOUT
            self.output_wait()
            self.term.put(r[0] & 0xff)
            self.c = 0
        elif code == 0o351:                  # .PRINT
            a = r[0]
            while True:
                b = self.rb(a)
                if b in (0, 0o200):
                    break
                self.output_wait()
                self.term.put(b)
                a += 1
            if b == 0:
                self.term.put(0o15)
                self.term.put(0o12)
        elif code == 0o350:                  # .EXIT
            raise Exit(f'.EXIT at {r[7] - 2:06o}, r0 {r[0]:06o}')
        elif code == 0o354:                  # .SETTOP
            top = min(r[0], RAM_TOP - 2)
            r[0] = top
            self.ww(0o50, top)
        elif code in (0o355, 0o352, 0o357):  # .RCTRLO .SRESET .HRESET
            self.c = 0
        elif code == 0o353:                  # .QSET: the queue's address is on the stack
            self.pop()
            self.c = 0
        elif code == 0o342:                  # .DSTATUS: R0 the device name, the answer's address on the stack
            buf = self.pop()
            kind = self.device(self.rw(r[0]))
            if kind is None:
                self.c = 1
                return
            for i, v in enumerate((4, 0, 1, 0) if kind == 'tt' else (0o100000, 0, 1, 0o177777)):
                self.ww(buf + 2 * i, v)
            self.c = 0
        elif code == 0o343:                  # .FETCH, .RELEAS: the address on the stack; handlers are resident
            r[0] = self.pop()
            self.c = 0
        elif code in (0o344, 0o345):         # .CSIGEN .CSISPC, and .GTLIN (an odd third word)
            if code == 0o345 and self.rw(r[6] + 4) & 1:
                self.gtlin()
                return
            cstring, defext, outspc = self.pop(), self.pop(), self.pop()
            if code == 0o345 and cstring:    # .CSISPC of a string in memory (DECUS C opens tt: so)
                self.csispc(cstring, outspc)
                return
            self.unknown(f'EMT {code:o} (the command string interpreter)')
            self.c = 1
        elif code in (0o346, 0o347):         # .LOCK .UNLOCK
            self.c = 0
        elif code == 0o374:
            c, ch = r[0] >> 8, r[0] & 0o377
            if c == 0:                       # .WAIT
                self.c = 0 if ch in self.chan else 1
            elif c in (3, 6):                # .PURGE .CLOSE
                self.close_chan(ch)
                self.c = 0
            elif c == 0o12:                  # .DATE
                t = time.localtime()
                y = t.tm_year - 1972
                r[0] = ((y >> 5) & 3) << 14 | t.tm_mon << 10 | t.tm_mday << 5 | y & 31
                self.c = 0
            else:
                self.c = 0
        elif 0o160 <= code <= 0o177:         # .CLOSE, version 1
            self.close_chan(code - 0o160)
            self.c = 0
        elif 0o200 <= code <= 0o237:         # .READ, .WRITE, version 1: R0 the block; the buffer, the word count
            buf, wcnt, crtn = self.pop(), self.pop(), self.pop()     # and the completion on the stack
            self.transfer_ch(code & 0o17, r[0], buf, wcnt, code >= 0o220)
        elif 0o240 <= code <= 0o257:         # .WAIT, version 1
            self.c = 0 if code - 0o240 in self.chan else 1
        elif code == 0o375:
            blk = r[0]
            req = self.rb(blk + 1)
            if req == 3:                     # .TRPSET
                self.trpset = self.rw(blk + 2)
                self.c = 0
            elif req == 0o21:                # .GTIM
                lt = time.localtime()
                ticks = int(((lt.tm_hour * 60 + lt.tm_min) * 60 + lt.tm_sec + time.time() % 1) * 50)
                buf = self.rw(blk + 2)
                self.ww(buf, ticks >> 16)
                self.ww(buf + 2, ticks & 0xffff)
                self.c = 0
            elif req == 0o34:                # .GVAL
                r[0] = self.rw(RMON + self.rw(blk + 2))
                self.c = 0
            elif req == 0o24:                # .TWAIT
                tb = self.rw(blk + 2)
                self.term.flush(force=True)
                time.sleep(((self.rw(tb) << 16) + self.rw(tb + 2)) / 50.0)
                self.c = 0
            elif req == 0o20:                # .GTJB: 8 words; 12 in V5's form (subcode 1) with a job block
                buf = self.rw(blk + 2)
                n = 12 if self.rb(blk) == 1 and self.rw(blk + 4) != 0o177775 else 8
                for i in range(0, 2 * n, 2):
                    self.ww(buf + i, 0)
                self.ww(buf + 2, RAM_TOP - 2)
                self.c = 0
            elif req in (1, 2):              # .LOOKUP .ENTER
                self.open_chan(blk, req == 2)
            elif req in (0o10, 0o11):        # .READ(W,C) .WRITE(W,C)
                self.transfer(blk, req == 0o11)
            elif req in (0o15, 0o31, 0o35):  # .CDFN .PROTECT .SCCA
                self.c = 0
            else:
                self.unknown(f'EMT 375 request {req:o} channel {self.rb(blk):o}')
                self.c = 1
        else:
            self.unknown(f'EMT {code:o}')
            self.c = 1

    def pop(self):
        v = self.rw(self.r[6])
        self.r[6] = (self.r[6] + 2) & 0xffff
        return v

    def device(self, word):
        """kind of a device by its RAD50 name: 'tt' (the terminal), 'file' (a disk), None (not here)"""
        name = rad50(word).strip()
        if name in ('TT', 'LP', 'LS') or name.isdigit():     # Fortran's units 5, 6, 7 are logical names
            return 'tt'
        if name in ('', 'DK', 'SY') or name[:2] in ('DK', 'SY', 'DX', 'DY', 'MX', 'MY', 'RK', 'DL', 'DU'):
            return 'file'
        return None

    def open_chan(self, blk, enter):
        dblk = self.rw(blk + 2)
        ch = self.rb(blk)
        kind = self.device(self.rw(dblk))
        name = (rad50(self.rw(dblk + 2)) + rad50(self.rw(dblk + 4))).strip() + '.' + rad50(self.rw(dblk + 6)).strip()
        if kind == 'tt' or kind and name == '.':
            self.chan[ch] = ('tt', None)
            self.r[0], self.c = 0, 0
            return
        path = os.path.join(self.files, name) if kind == 'file' and self.files else None
        if path is None or not enter and not os.path.isfile(path):
            self.wb(0o52, 1)                 # file not found
            self.c = 1
            return
        f = open(path, 'w+b' if enter else 'r+b')
        self.close_chan(ch)
        self.chan[ch] = ('file', f)
        if enter:                            # the size asked for; 0 and -1 ask for the largest space
            size = self.rw(blk + 4) if self.rw(blk + 4) not in (0, 0o177777) else 0o177777
        else:
            size = (os.path.getsize(path) + 511) // 512
        self.r[0], self.c = size, 0

    def transfer(self, blk, write):
        self.transfer_ch(self.rb(blk), self.rw(blk + 2), self.rw(blk + 4), self.rw(blk + 6), write)

    def transfer_ch(self, ch, block, buf, wcnt, write):
        kind, f = self.chan.get(ch, (None, None))
        if kind is None:
            self.wb(0o52, 2)                 # channel not open
            self.c = 1
            return
        if kind == 'tt':
            if write:
                for i in range(2 * wcnt):
                    b = self.rb(buf + i)
                    if b:
                        self.output_wait()
                        self.term.put(b)
                self.r[0] = wcnt
            else:                            # a line, with its CR LF
                n = 0
                while n < 2 * wcnt:
                    k = self.term.getline_char()
                    if k is None:
                        self.wait_input()
                        continue
                    self.wb(buf + n, k)
                    n += 1
                    if k == 0o12:
                        break
                self.r[0] = (n + 1) // 2
            self.c = 0
            return
        if write:
            f.seek(block * 512)
            f.write(bytes(self.rb(buf + i) for i in range(2 * wcnt)))
            f.flush()
            self.r[0] = wcnt
        else:
            f.seek(block * 512)
            data = f.read(2 * wcnt)
            if not data:
                self.wb(0o52, 0)             # end of file
                self.c = 1
                return
            data += bytes(2 * wcnt - len(data))
            for i, b in enumerate(data):
                self.wb(buf + i, b)
            self.r[0] = wcnt
        self.c = 0

    def close_chan(self, ch):
        kind, f = self.chan.pop(ch, (None, None))
        if f:
            f.close()

    def gtlin(self):
        """.GTLIN: the prompt (as .PRINT, if any), a line from the terminal into the buffer, without its CR LF"""
        sp = self.r[6]
        prompt, buf = self.rw(sp + 2), self.rw(sp + 6)
        self.r[6] = (sp + 8) & 0xffff
        a = prompt
        while prompt and self.rb(a) not in (0, 0o200):
            self.output_wait()
            self.term.put(self.rb(a))
            a += 1
        n = 0
        while True:
            k = self.term.getline_char()
            if k is None:
                self.wait_input()
                continue
            if k == 0o12:
                break
            if k != 0o15 and n < 80:
                self.wb(buf + n, k)
                n += 1
        self.wb(buf + n, 0)
        self.c = 0

    def csispc(self, a, outspc):
        """.CSISPC of a string: out1,out2,out3=in1,...,in6 into 3 specs of 5 words (device, name, name,
        extension, size; RAD50) and 6 of 4 at outspc; a spec without a device takes the one before it (DK:
        for the first of each side). Switches are not read: their count, 0, is pushed."""
        text = ''
        while self.rb(a) and len(text) < 80:
            text += chr(self.rb(a) & 0o177).upper()
            a += 1

        def r50(s):
            return sum(R50.index(ch) * 40 ** (2 - i) for i, ch in enumerate((s + '   ')[:3]) if ch in R50)
        for i in range(39):
            self.ww(outspc + 2 * i, 0)
        outs, _, ins = text.rpartition('=')
        for first, words, count, specs in ((0, 5, 3, outs), (15, 4, 6, ins)):
            dev = 'DK'
            for n, spec in enumerate(specs.split(',')[:count]):
                spec = spec.split('/')[0].split('[')[0].strip()
                if not spec:
                    continue
                if ':' in spec:
                    dev, spec = spec.split(':', 1)
                name, _, ext = spec.partition('.')
                base = outspc + 2 * (first + words * n)
                for i, s in enumerate((dev, name[:3], name[3:6], ext[:3])):
                    self.ww(base + 2 * i, r50(s))
        self.push(0)
        self.c = 0

    def unknown(self, what):
        log = os.environ.get('RT11PLAY_TRACE')
        if log:
            with open(log, 'a') as f:
                f.write(f'{what} at pc {self.r[7] - 2:o}\n')

    def wait_input(self, blocked=True):
        """no key yet; blocked: the program waits for it (its time goes on, it does not catch up later)"""
        t = time.time()
        self.term.flush()
        self.idle += 1
        if self.idle > 20:
            time.sleep(0.003)
        if blocked:
            self.t0 += time.time() - t

    def output_wait(self):
        """the program waits while the line has more than RT-11's buffer to send: that time is the
        program's too, so it is not caught up afterwards with more instructions a second"""
        t = time.time()
        while True:
            wait = self.term.busy()          # read once: it goes down while we look
            if wait <= 0:
                break
            self.term.flush()
            time.sleep(min(wait, 0.01))
        self.t0 += time.time() - t

    # ------------------------------------------------------------------ processor
    def run(self):
        try:
            while True:
                for _ in range(2000):
                    if self.debug:
                        self.prof[self.r[7]] = self.prof.get(self.r[7], 0) + 1
                    self.step()
                self.count += 2000
                self.term.flush()
                if self.ips:
                    ahead = self.count / self.ips - (time.time() - self.t0)
                    if ahead > 0.002:
                        time.sleep(ahead)
                    elif ahead < -0.5:
                        self.t0 = time.time() - self.count / self.ips
                self.interrupts()
        except Halt as h:
            if self.debug:
                self.debug.write(f'halt: {h!r}\n')
        finally:
            if self.debug:
                top = sorted(self.prof.items(), key=lambda x: -x[1])[:40]
                self.debug.write('profile (pc, count):\n' + ''.join(f'  {a:06o} {n}\n' for a, n in top))
                self.debug.close()

    def interrupts(self):
        # the keyboard's and the clock's interrupts go to a handler of the program's own in the vector; RT-11's
        # own handlers are the EMTs here, and its vectors are 0
        mem = self.mem
        if self.rcsr & 0o100 and self.pri < 4 and (mem[0o60] | mem[0o61]) and self.term.ready():
            self.trap(0o60)
        elif self.clock() and self.lks & 0o100 and self.pri < 6 and (mem[0o100] | mem[0o101]):
            self.trap(0o100)

    def step(self):
        r = self.r
        pc = r[7]
        try:
            op = self.rw(pc)
            r[7] = (pc + 2) & 0xffff
            self.execute(op)
        except Trap as t:
            if self.debug:
                self.debug.write(f'{self.count:9d} trap {t.vector:o} at {pc:06o} op {self.mem[pc] | self.mem[pc + 1] << 8:06o}\n')
            if t.vector in (4, 0o10) and self.trpset:
                self.trap_rt11(t.vector)
            elif t.vector in (4, 0o10):
                self.term.flush(force=True)
                os.write(self.term.fout, f'\r\n?MON-F-Trap to {t.vector:o} {pc:06o}\r\n'.encode())
                raise Halt()
            else:
                self.trap(t.vector)

    def trap_rt11(self, vector):
        handler = self.trpset
        self.trpset = 0                      # RT-11 clears it, the handler sets it again
        self.push(self.psw)
        self.push(self.r[7])
        self.r[7] = handler
        self.c = 1 if vector == 0o10 else 0

    def fis(self, op):
        """B is at (R), A at (R)+4; A = A op B and R moves past B"""
        r = self.r
        reg = op & 7
        fn = (op >> 3) & 7
        if fn > 3:
            raise Trap(0o10)
        p = r[reg]
        b = dec_to_float(self.rw(p), self.rw(p + 2))
        a = dec_to_float(self.rw(p + 4), self.rw(p + 6))
        if fn == 3 and b == 0:
            self.n, self.z, self.v, self.c = 0, 0, 1, 1
            raise Trap(0o244)
        res = (a + b, a - b, a * b, a / b if b else 0.0)[fn]
        hi, lo, err = float_to_dec(res)
        if err:
            self.n, self.z, self.v, self.c = int(res < 0), 0, 1, 0
            raise Trap(0o244)
        self.ww(p + 4, hi)
        self.ww(p + 6, lo)
        r[reg] = (p + 4) & 0xffff
        self.n, self.z, self.v, self.c = int(hi & 0x8000 != 0), int(hi == 0 and lo == 0), 0, 0

    # ------------------------------------------------------------------ FP11
    # The accumulators hold D_floating patterns: sign, an 8-bit exponent excess 128, a 55-bit fraction after a
    # hidden 1 (0.1fff... x 2^(exp-128)); in F mode the low 32 bits are 0. Arithmetic is exact (fractions), then
    # rounded (FT=0: half a unit away from zero) or chopped (FT=1) to 24 or 56 bits.
    def fp_d(self):
        return bool(self.fps & 0o200)

    def fp_ea(self, op, n):
        """the operand address of op's low 6 bits for n bytes: -1-reg for mode 0; ('imm', address) immediate"""
        mode, reg = (op >> 3) & 7, op & 7
        r = self.r
        if mode == 0:
            return -1 - reg
        if mode == 2 and reg == 7:
            a = r[7]
            r[7] = (a + 2) & 0xffff
            return ('imm', a)
        if mode == 2:
            a = r[reg]
            r[reg] = (a + n) & 0xffff
            return a
        if mode == 4:
            a = (r[reg] - n) & 0xffff
            r[reg] = a
            return a
        return self.ea(mode, reg, False)

    def fp_read(self, a, words):
        """a float operand: its pattern (64 bits) from memory or an accumulator"""
        if isinstance(a, tuple):
            return self.rw(a[1]) << 48
        if a < 0:
            i = -1 - a
            if i > 5:
                self.fp_error(2, True)
            return self.ac[i]
        v = 0
        for k in range(4):
            v = v << 16 | (self.rw(a + 2 * k) if k < words else 0)
        return v

    def fp_write(self, a, raw, words):
        if a < 0:
            i = -1 - a
            if i > 5:
                self.fp_error(2, True)
            self.ac[i] = raw if words == 4 else raw & ~0xffffffff
            return
        if isinstance(a, tuple):
            a = a[1]
        for k in range(words):
            self.ww(a + 2 * k, raw >> (48 - 16 * k) & 0xffff)

    def int_read(self, a, n):
        if isinstance(a, tuple):
            return self.rw(a[1]) << (16 if n == 4 else 0)
        if a < 0:
            v = self.r[-1 - a]
            return v << 16 if n == 4 else v
        return self.rw(a) << 16 | self.rw(a + 2) if n == 4 else self.rw(a)

    def int_write(self, a, v, n):
        if isinstance(a, tuple):
            a = a[1]
        if a < 0:
            self.r[-1 - a] = (v >> 16 if n == 4 else v) & 0xffff
        elif n == 4:
            self.ww(a, v >> 16 & 0xffff)
            self.ww(a + 2, v & 0xffff)
        else:
            self.ww(a, v & 0xffff)

    def fp_error(self, code, trap):
        self.fps |= 0o100000
        self.fec = code
        if trap and not self.fps & 0o40000:
            raise Trap(0o244)

    @staticmethod
    def fp_value(raw):
        exp = raw >> 55 & 0xff
        if exp == 0:
            return Fraction(0)
        v = Fraction(raw & ((1 << 55) - 1) | 1 << 55, 1 << 56) * Fraction(2) ** (exp - 128)
        return -v if raw >> 63 else v

    def fp_round(self, x, bits):
        """an exact nonzero value rounded (FT=0) or chopped (FT=1) to a bits-bit fraction: (sign, mantissa, e) with
        2^(bits-1) <= mantissa < 2^bits and the value mantissa / 2^bits x 2^e"""
        sign = 1 if x < 0 else 0
        a = -x if sign else x
        e = a.numerator.bit_length() - a.denominator.bit_length()
        while a >= Fraction(2) ** e:
            e += 1
        while a < Fraction(2) ** (e - 1):
            e -= 1
        m = a / Fraction(2) ** e * (1 << bits)
        if not self.fps & 0o40:
            m += Fraction(1, 2)
        mi = m.numerator // m.denominator
        if mi >> bits:
            mi >>= 1
            e += 1
        return sign, mi, e

    def fp_pack(self, x, bits=None):
        """an exact value -> a pattern of the mode's precision (or bits); overflow and underflow as the FP11 has
        them: 0 stored, unless their traps are on"""
        if bits is None:
            bits = 56 if self.fp_d() else 24
        if x == 0:
            return 0
        sign, mi, e = self.fp_round(x, bits)
        exp = e + 128
        raw = sign << 63 | (exp & 0xff) << 55 | (mi & ((1 << (bits - 1)) - 1)) << (56 - bits)
        if exp > 255:
            self.fpv = 1
            if self.fps & 0o1000:
                self.fp_error(8, True)
                return raw
            self.fp_error(8, False)
            return 0
        if exp < 1:
            if self.fps & 0o2000:
                self.fp_error(10, True)
                return raw
            self.fp_error(10, False)
            return 0
        return raw

    def fp_fcc(self, raw, v=0, c=0):
        nonzero = raw >> 55 & 0xff
        n = 8 if raw >> 63 and nonzero else 0
        z = 0 if nonzero else 4
        self.fps = (self.fps & ~0o17) | n | z | v << 1 | c

    def fp_src(self, op, words):
        raw = self.fp_read(self.fp_ea(op, 2 * words), words)
        if raw >> 63 and not raw >> 55 & 0xff and self.fps & 0o4000:
            self.fp_error(12, True)            # -0: an undefined variable
        return raw

    def fp11(self, op):
        r = self.r
        words = 4 if self.fp_d() else 2
        opc = (op >> 8) & 0o17
        acn = (op >> 6) & 3
        long_ = bool(self.fps & 0o100)
        self.fpv = 0
        if opc == 0:
            kind = (op >> 6) & 3
            if kind == 0:                      # CFCC SETF SETI SETD SETL
                if op == 0o170000:
                    self.n, self.z, self.v, self.c = (self.fps >> 3) & 1, (self.fps >> 2) & 1, (self.fps >> 1) & 1, self.fps & 1
                elif op == 0o170001:
                    self.fps &= ~0o200
                elif op == 0o170002:
                    self.fps &= ~0o100
                elif op == 0o170011:
                    self.fps |= 0o200
                elif op == 0o170012:
                    self.fps |= 0o100
                else:
                    self.fp_error(2, True)
            elif kind == 1:                    # LDFPS
                self.fps = self.int_read(self.fp_ea(op, 2), 2) & 0o147777
            elif kind == 2:                    # STFPS
                self.int_write(self.fp_ea(op, 2), self.fps, 2)
            else:                              # STST: the error code and address
                a = self.fp_ea(op, 4)
                if isinstance(a, int) and a < 0:
                    self.int_write(a, self.fec, 2)
                else:
                    self.int_write(a, self.fec << 16 | self.fea, 4)
            return
        if opc == 1:                           # CLRF TSTF ABSF NEGF
            kind = (op >> 6) & 3
            a = self.fp_ea(op, 2 * words)
            if kind == 0:
                self.fp_write(a, 0, words)
                self.fp_fcc(0)
                return
            raw = self.fp_read(a, words)
            if raw >> 63 and not raw >> 55 & 0xff and self.fps & 0o4000:
                self.fp_error(12, True)
            if kind == 1:
                self.fp_fcc(raw)
                return
            if not raw >> 55 & 0xff:
                raw = 0
            elif kind == 2:
                raw &= ~(1 << 63)
            else:
                raw ^= 1 << 63
            self.fp_write(a, raw, words)
            self.fp_fcc(raw)
            return
        if opc in (2, 3, 4, 6, 7, 9):          # MULF MODF ADDF SUBF CMPF DIVF: src, AC
            b = self.fp_value(self.fp_src(op, words))
            a = self.fp_value(self.ac[acn])
            if opc == 7:                       # CMPF: src - AC
                d = b - a
                self.fps = (self.fps & ~0o17) | (8 if d < 0 else 0) | (4 if d == 0 else 0)
                return
            if opc == 9 and b == 0:
                self.fp_error(4, True)
                return
            if opc == 3:                       # MODF: the product's integer part to AC+1 (AC even), its fraction to AC
                p = a * b
                if p:                          # the product to 32 or 64 bits first
                    sg, mi, e = self.fp_round(p, 64 if self.fp_d() else 32)
                    p = (-1 if sg else 1) * Fraction(mi, 1 << (64 if self.fp_d() else 32)) * Fraction(2) ** e
                ip = Fraction(int(p))          # toward 0
                frac = self.fp_pack(p - ip)
                if not acn & 1:
                    self.ac[acn | 1] = self.fp_pack(ip)
                self.ac[acn] = frac
                self.fp_fcc(frac)
                return
            res = {2: a * b, 4: a + b, 6: a - b, 9: a / b if b else 0}[opc]
            raw = self.fp_pack(res)
            self.ac[acn] = raw
            self.fp_fcc(raw, self.fpv)
            return
        if opc == 5:                           # LDF
            raw = self.fp_src(op, words)
            if not raw >> 55 & 0xff:
                raw = 0
            self.ac[acn] = raw
            self.fp_fcc(raw)
            return
        if opc == 8:                           # STF
            self.fp_write(self.fp_ea(op, 2 * words), self.ac[acn], words)
            return
        if opc == 0o12:                        # STEXP
            raw = self.ac[acn]
            e = (raw >> 55 & 0xff) - 128
            self.int_write(self.fp_ea(op, 2), e & 0xffff, 2)
            self.fps = (self.fps & ~0o17) | (8 if e < 0 else 0) | (4 if e == 0 else 0)
            self.n, self.z, self.v, self.c = int(e < 0), int(e == 0), 0, 0
            return
        if opc == 0o13:                        # STCFI: to an integer, toward 0
            n = 4 if long_ else 2
            v = int(self.fp_value(self.ac[acn]))
            lim = 1 << (31 if long_ else 15)
            c = 0
            if not -lim <= v < lim:
                v, c = 0, 1
            self.int_write(self.fp_ea(op, n), v & ((1 << 8 * n) - 1), n)
            self.fps = (self.fps & ~0o17) | (8 if v < 0 else 0) | (4 if v == 0 else 0) | c
            self.n, self.z, self.v, self.c = int(v < 0), int(v == 0), 0, c
            if c:
                self.fp_error(6, bool(self.fps & 0o400))
            return
        if opc == 0o14:                        # STCFD/STCDF: stored in the other precision
            raw = self.ac[acn]
            if self.fp_d():
                raw = self.fp_pack(self.fp_value(raw), 24)
                self.fp_write(self.fp_ea(op, 4), raw, 2)
            else:
                self.fp_write(self.fp_ea(op, 8), raw, 4)
            self.fp_fcc(raw, self.fpv)
            return
        if opc == 0o15:                        # LDEXP
            e = self.int_read(self.fp_ea(op, 2), 2)
            e = e - 0x10000 if e & 0x8000 else e
            raw = self.ac[acn]
            if e + 128 > 255 or e + 128 < 1:
                raw = 0
                self.fp_error(8 if e > 0 else 10, False)
            else:
                raw = (raw & ~(0xff << 55)) | (e + 128) << 55
            self.ac[acn] = raw
            self.fp_fcc(raw)
            return
        if opc == 0o16:                        # LDCIF: from an integer
            n = 4 if long_ else 2
            v = self.int_read(self.fp_ea(op, n), n)
            if v >> (8 * n - 1):
                v -= 1 << 8 * n
            raw = self.fp_pack(Fraction(v))
            self.ac[acn] = raw
            self.fp_fcc(raw)
            return
        # opc 0o17: LDCDF/LDCFD: loaded from the other precision
        if self.fp_d():
            raw = self.fp_src(op, 2)
        else:
            raw = self.fp_src(op, 4)
            raw = self.fp_pack(self.fp_value(raw), 24)
        if not raw >> 55 & 0xff:
            raw = 0
        self.ac[acn] = raw
        self.fp_fcc(raw, self.fpv)

    def nz(self, v, byte):
        if byte:
            self.n, self.z = (v >> 7) & 1, int(v & 0xff == 0)
        else:
            self.n, self.z = (v >> 15) & 1, int(v & 0xffff == 0)

    def execute(self, op):
        r = self.r
        code = op >> 12
        if code not in (0, 0o7, 0o10, 0o17):
            byte = code >= 0o10 and code != 0o16
            kind = code & 7 if code != 0o16 else 0o16
            sa = self.ea((op >> 9) & 7, (op >> 6) & 7, byte)
            src = self.get(sa, byte)
            da = self.ea((op >> 3) & 7, op & 7, byte)
            mask, sign = (0xff, 0x80) if byte else (0xffff, 0x8000)
            if kind == 1:                    # MOV
                if byte and da < 0:
                    r[-1 - da] = src | 0xff00 if src & 0x80 else src
                else:
                    self.put(da, src, byte)
                self.nz(src, byte)
                self.v = 0
            elif kind == 2:                  # CMP
                dst = self.get(da, byte)
                res = (src - dst) & mask
                self.nz(res, byte)
                self.v = int(((src ^ dst) & ~(dst ^ res) & sign) != 0)
                self.c = int(src < dst)
            elif kind == 3:                  # BIT
                res = src & self.get(da, byte)
                self.nz(res, byte)
                self.v = 0
            elif kind == 4:                  # BIC
                res = self.get(da, byte) & ~src & mask
                self.put(da, res, byte)
                self.nz(res, byte)
                self.v = 0
            elif kind == 5:                  # BIS
                res = self.get(da, byte) | src
                self.put(da, res, byte)
                self.nz(res, byte)
                self.v = 0
            elif kind == 6:                  # ADD
                dst = self.get(da, False)
                res = src + dst
                self.c = res >> 16
                res &= 0xffff
                self.put(da, res, False)
                self.nz(res, False)
                self.v = int((~(src ^ dst) & (src ^ res) & 0x8000) != 0)
            else:                            # SUB
                dst = self.get(da, False)
                res = (dst - src) & 0xffff
                self.put(da, res, False)
                self.nz(res, False)
                self.v = int(((src ^ dst) & ~(src ^ res) & 0x8000) != 0)
                self.c = int(dst < src)
            return
        if code == 0o7:
            sub = (op >> 9) & 7
            reg = (op >> 6) & 7
            if sub == 5 and op & 0o777700 == 0o075000:   # FIS: FADD FSUB FMUL FDIV
                self.fis(op)
                return
            if sub == 7:                     # SOB
                r[reg] = (r[reg] - 1) & 0xffff
                if r[reg]:
                    r[7] = (r[7] - 2 * (op & 0o77)) & 0xffff
                return
            sa = self.ea((op >> 3) & 7, op & 7, False)
            src = self.get(sa, False)
            if sub == 0:                     # MUL
                a = r[reg] - 0x10000 if r[reg] & 0x8000 else r[reg]
                b = src - 0x10000 if src & 0x8000 else src
                p = a * b
                if reg & 1:
                    r[reg] = p & 0xffff
                else:
                    r[reg], r[reg | 1] = (p >> 16) & 0xffff, p & 0xffff
                self.n, self.z, self.v = int(p < 0), int(p == 0), 0
                self.c = int(not -0x8000 <= p < 0x8000)
            elif sub == 1:                   # DIV
                d = (r[reg] << 16) | r[reg | 1]
                if d & 0x80000000:
                    d -= 0x100000000
                b = src - 0x10000 if src & 0x8000 else src
                if b == 0:
                    self.v = self.c = 1
                    return
                q = abs(d) // abs(b)
                if (d < 0) != (b < 0):
                    q = -q
                rem = d - q * b
                if not -0x8000 <= q < 0x8000:
                    self.v, self.c = 1, 0
                    return
                r[reg], r[reg | 1] = q & 0xffff, rem & 0xffff
                self.n, self.z, self.v, self.c = int(q < 0), int(q == 0), 0, 0
            elif sub == 2:                   # ASH
                sh = src & 0o77
                v = r[reg] - 0x10000 if r[reg] & 0x8000 else r[reg]
                if sh & 0o40:
                    sh = 64 - sh
                    res = v >> sh
                    self.c = (v >> (sh - 1)) & 1
                elif sh:
                    res = v << sh
                    self.c = (res >> 16) & 1
                else:
                    res, self.c = v, 0
                res16 = res & 0xffff
                self.v = int(((v ^ res16) & 0x8000) != 0) if not src & 0o40 and sh else 0
                r[reg] = res16
                self.nz(res16, False)
            elif sub == 3:                   # ASHC
                sh = src & 0o77
                v = (r[reg] << 16) | r[reg | 1]
                if v & 0x80000000:
                    v -= 0x100000000
                if sh & 0o40:
                    sh = 64 - sh
                    res = v >> sh
                    self.c = (v >> (sh - 1)) & 1
                elif sh:
                    res = v << sh
                    self.c = (res >> 32) & 1
                else:
                    res, self.c = v, 0
                res32 = res & 0xffffffff
                self.v = int(((v ^ res32) & 0x80000000) != 0) if not src & 0o40 and sh else 0
                r[reg], r[reg | 1] = res32 >> 16, res32 & 0xffff
                self.n, self.z = (res32 >> 31) & 1, int(res32 == 0)
            elif sub == 4:                   # XOR
                res = r[reg] ^ src
                self.put(sa, res, False)
                self.nz(res, False)
                self.v = 0
            else:
                raise Trap(0o10)
            return
        if code == 0o17:
            if not self.fpu:
                raise Trap(0o10)             # floating point is not there
            self.fp11(op)
            return
        # code 0 or 010: single operand, branches, misc
        byte = code == 0o10
        if (op & 0o074000) == 0 and (op & 0o003400 or byte):  # branches: 000400-003777, 100000-103777
            off = op & 0o377
            if off & 0o200:
                off -= 0o400
            b = (op >> 8) & 0o207
            n, z, v, c = self.n, self.z, self.v, self.c
            take = {
                0o001: True, 0o002: not z, 0o003: z, 0o004: n == v, 0o005: n != v, 0o006: not z and n == v,
                0o007: z or n != v, 0o200: not n, 0o201: n, 0o202: not c and not z, 0o203: c or z,
                0o204: not v, 0o205: v, 0o206: not c, 0o207: c}[b]
            if take:
                r[7] = (r[7] + 2 * off) & 0xffff
            return
        if op < 0o400 and not byte:
            if op == 0:                      # HALT
                raise Halt(f'HALT at {(r[7] - 2) & 0xffff:06o}')
            if op == 1:                      # WAIT: for an interrupt
                time.sleep(0.005)
                self.interrupts()
                return
            if op in (2, 6):                 # RTI RTT
                r[7] = self.pop()
                self.psw = self.pop()
                return
            if op == 3:
                raise Trap(0o14)
            if op == 4:
                raise Trap(0o20)
            if op == 5:                      # RESET
                return
            if op & 0o177770 == 0o200:       # RTS
                reg = op & 7
                r[7] = r[reg]
                r[reg] = self.pop()
                return
            if 0o240 <= op <= 0o277:         # condition codes
                bits = op & 0o17
                val = 1 if op & 0o20 else 0
                if bits & 8: self.n = val
                if bits & 4: self.z = val
                if bits & 2: self.v = val
                if bits & 1: self.c = val
                return
            if op & 0o177700 == 0o100:       # JMP
                mode = (op >> 3) & 7
                if mode == 0:
                    raise Trap(4)
                r[7] = self.ea(mode, op & 7, False)
                return
            if op & 0o177700 == 0o300:       # SWAB
                a = self.ea((op >> 3) & 7, op & 7, False)
                v = self.get(a, False)
                v = ((v >> 8) | (v << 8)) & 0xffff
                self.put(a, v, False)
                self.nz(v, True)
                self.v = self.c = 0
                return
            raise Trap(0o10)
        if not byte and op & 0o177000 == 0o004000:  # JSR
            mode = (op >> 3) & 7
            if mode == 0:
                raise Trap(4)
            a = self.ea(mode, op & 7, False)
            reg = (op >> 6) & 7
            self.push(r[reg])
            r[reg] = r[7]
            r[7] = a
            return
        if op & 0o177400 == 0o104000:        # EMT
            self.emt(op & 0o377)
            return
        if op & 0o177400 == 0o104400:        # TRAP
            raise Trap(0o34)
        if not byte and op & 0o177700 == 0o006400:  # MARK
            r[6] = (r[7] + 2 * (op & 0o77)) & 0xffff
            r[7] = r[5]
            r[5] = self.pop()
            return
        ins = (op >> 6) & 0o77
        mode, reg = (op >> 3) & 7, op & 7
        if byte and ins == 0o64:             # MTPS
            a = self.ea(mode, reg, True)
            v = self.get(a, True)
            self.psw = (self.psw & 0o177400) | (v & 0o357)
            return
        if byte and ins == 0o67:             # MFPS
            a = self.ea(mode, reg, True)
            v = self.psw & 0xff
            if a < 0:
                r[-1 - a] = v | 0xff00 if v & 0x80 else v
            else:
                self.put(a, v, True)
            self.nz(v, True)
            self.v = 0
            return
        if not byte and ins == 0o67:         # SXT
            a = self.ea(mode, reg, False)
            v = 0xffff if self.n else 0
            self.put(a, v, False)
            self.z, self.v = int(not self.n), 0
            return
        if ins in (0o65, 0o66):              # MFPI MTPI: one address space here
            a = self.ea(mode, reg, False)
            if ins == 0o65:
                v = self.get(a, False)
                self.push(v)
            else:
                v = self.pop()
                self.put(a, v, False)
            self.nz(v, False)
            self.v = 0
            return
        if not 0o50 <= ins <= 0o63:
            raise Trap(0o10)
        a = self.ea(mode, reg, byte)
        mask, sign = (0xff, 0x80) if byte else (0xffff, 0x8000)
        if ins == 0o50:                      # CLR
            self.put(a, 0, byte)
            self.n, self.z, self.v, self.c = 0, 1, 0, 0
            return
        d = self.get(a, byte)
        if ins == 0o51:                      # COM
            res = ~d & mask
            self.v, self.c = 0, 1
        elif ins == 0o52:                    # INC
            res = (d + 1) & mask
            self.v = int(d == sign - 1)
        elif ins == 0o53:                    # DEC
            res = (d - 1) & mask
            self.v = int(d == sign)
        elif ins == 0o54:                    # NEG
            res = -d & mask
            self.v, self.c = int(res == sign), int(res != 0)
        elif ins == 0o55:                    # ADC
            res = (d + self.c) & mask
            self.v = int(self.c and d == sign - 1)
            self.c = int(self.c and d == mask)
        elif ins == 0o56:                    # SBC
            res = (d - self.c) & mask
            self.v = int(self.c and d == sign)
            self.c = int(self.c and d == 0)
        elif ins == 0o57:                    # TST
            self.nz(d, byte)
            self.v = self.c = 0
            return
        elif ins == 0o60:                    # ROR
            res = (d >> 1) | (sign if self.c else 0)
            self.c = d & 1
            self.nz(res, byte)
            self.v = self.n ^ self.c
            self.put(a, res, byte)
            return
        elif ins == 0o61:                    # ROL
            res = ((d << 1) | self.c) & mask
            self.c = int(d & sign != 0)
            self.nz(res, byte)
            self.v = self.n ^ self.c
            self.put(a, res, byte)
            return
        elif ins == 0o62:                    # ASR
            res = (d >> 1) | (d & sign)
            self.c = d & 1
            self.nz(res, byte)
            self.v = self.n ^ self.c
            self.put(a, res, byte)
            return
        else:                                # ASL
            res = (d << 1) & mask
            self.c = int(d & sign != 0)
            self.nz(res, byte)
            self.v = self.n ^ self.c
            self.put(a, res, byte)
            return
        self.put(a, res, byte)
        self.nz(res, byte)


def main():
    if os.environ.get('RT11PLAY_DEBUG'):
        import faulthandler, signal
        faulthandler.register(signal.SIGUSR1, open(os.environ['RT11PLAY_DEBUG'] + '.stack', 'w'))
    args = sys.argv[1:]
    baud, ips, log, latin, koi8, sj, files, fpu = 4800, 500000, None, False, False, False, None, False
    while args and args[0].startswith('--'):
        opt = args.pop(0)
        if opt == '--baud':
            baud = int(args.pop(0))
        elif opt == '--ips':
            ips = int(args.pop(0))
        elif opt == '--log':
            log = args.pop(0)
        elif opt == '--latin':
            latin = True
        elif opt == '--koi8':
            koi8 = True
        elif opt == '--sj':
            sj = True
        elif opt == '--fpu':
            fpu = True
        elif opt == '--dir':
            files = args.pop(0)
            if not os.path.isdir(files):
                sys.exit(f'rt11play: {files}: not a directory')
        else:
            sys.exit(__doc__)
    if len(args) != 1:
        sys.exit(__doc__)
    image = open(args[0], 'rb').read()
    term = Terminal(baud, log, latin, koi8)
    try:
        Machine(image, term, ips, sj, files, fpu).run()
    finally:
        term.close()


if __name__ == '__main__':
    main()
