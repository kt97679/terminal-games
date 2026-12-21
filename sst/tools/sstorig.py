#!/usr/bin/env python3
"""sstorig.py - SST.SAV (RT-11 FORTRAN IV, threaded code, overlaid) in rt11play's PDP-11 on a script.
Script lines: "k c" a key; "g t" the time of day .GTIM gives (ticks), "l n" stop after n terminal reads."""
import os, sys, collections
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.append(os.path.join(HERE, '..', '..', 'stalk', 'tools'))
import rt11play as R
from routines import SAV

class Stop(Exception):
    pass

class Term:
    def __init__(self): self.out = bytearray()
    def put(self, b): self.out.append(b & 0x7f)
    def ready(self): return False
    def getkey(self): return None
    def getline_char(self): return None
    def busy(self): return 0
    def flush(self, force=False): pass
    def close(self): pass
    def poll(self): pass

class Machine(R.Machine):
    def __init__(self, script, files=None, trace=False, fpu=False):
        self.term = Term()
        files = files or os.environ.get('SST_FILES') or None
        super().__init__(open(SAV, 'rb').read(), self.term, 0, sj=True, files=files, fpu=fpu)
        self.k, self.ticks, self.ring, self.lines = [], 0, [], 0
        self.trace = trace
        self.disp = collections.defaultdict(collections.Counter)   # op -> Counter of R4 advances
        self.tpcs = collections.Counter()                          # threaded addresses executed
        self.prev = None
        self.icount = 0
        self.looks = 0
        self.ngtim = 0
        for line in script:
            w = line.split()
            if w and w[0] == 'k': self.k.append(int(w[1]))
            elif w and w[0] == 'g': self.ticks = int(w[1])

    def typed(self, k):
        out = self.term.out
        if k in (0o15, 0o12):
            self.ring += [0o15, 0o12]; self.lines += 1; out += b'\r\n'
        elif k in (0o177, 0o10):
            if self.ring and self.ring[-1] != 0o12:
                self.ring.pop(); out += b'\b \b'
        elif k >= 0o40:
            self.ring.append(k); out.append(k)

    def take(self):
        if not self.ring or not self.lines: return None
        k = self.ring.pop(0)
        if k == 0o12: self.lines -= 1
        return k

    def key(self):
        while True:
            k = self.take()
            if k is not None: return k
            if not self.k: raise Stop()
            k = self.k.pop(0)
            self.typed(k - 32 if 0o141 <= k <= 0o172 else k)

    def transfer_ch(self, ch, block, buf, wcnt, write):
        kind, f = self.chan.get(ch, (None, None))
        if kind != 'tt' or write:
            return super().transfer_ch(ch, block, buf, wcnt, write)
        n = 0
        while n < 2 * wcnt:
            k = self.key()
            self.wb(buf + n, k); n += 1
            if k == 0o12: break
        self.r[0] = (n + 1) // 2; self.c = 0

    def emt(self, code):
        r = self.r
        if code == 0o375 and self.rb(r[0] + 1) == 0o21:   # .GTIM: the script's time, a tick more at each reading
            buf = self.rw(r[0] + 2)
            t = self.ticks + self.ngtim
            self.ngtim += 1
            self.ww(buf, t >> 16 & 0xffff); self.ww(buf + 2, t & 0xffff)
            self.c = 0
            return
        if code == 0o340:                                   # .TTYIN: waits (BCS .-2 after it), or looks
            if self.rw(r[7]) == 0o103776:
                r[0] = self.key(); self.c = 0
            else:
                self.looks += 1
                k = self.take()
                if k is None and self.k and self.k[0] < 0:     # "k -1": a key typed while the program looks
                    self.k.pop(0); k = self.k.pop(0); self.typed(k); k = self.take()
                if k is None:
                    self.c = 1
                else:
                    r[0] = k; self.c = 0
            return
        if code == 0o350:
            raise Stop()
        return super().emt(code)

    def step(self):
        self.icount += 1
        if self.trace:
            pc = self.r[7]
            if self.mem[pc] == 0o134 and self.mem[pc + 1] == 0:   # JMP @(R4)+: the next threaded op
                r4 = self.r[4]
                op = self.mem[r4] | self.mem[r4 + 1] << 8
                if self.prev:
                    self.disp[self.prev[1]][(r4 - self.prev[0] - 2) & 0xffff] += 1
                self.prev = (r4, op)
                self.tpcs[r4] += 1
        super().step()

def run(script, limit=500_000_000, trace=False):
    lines = script.splitlines() if isinstance(script, str) else list(script)
    m = Machine(lines, trace=trace)
    try:
        for _ in range(limit): m.step()
    except (Stop, R.Halt):
        pass
    return m

def keys(*lines):
    return ['k %d' % c for l in lines for c in (l + '\r').encode()]

if __name__ == '__main__':
    m = run(keys(*sys.argv[1:]))
    sys.stdout.write(m.term.out.decode('latin-1').replace('\r', ''))
