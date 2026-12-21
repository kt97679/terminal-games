#!/usr/bin/env python3
"""cover.py - which statements of SST.SAV a set of scripts runs: the original traced on fuzz.py's random games
(or the scripts in files), its threaded ops' addresses mapped back to the routines (allr.txt, decomp.py -r all).

    cover.py [-n N] [-s SEED] [-l LINES] [FILE...]     prints the statements never run, routine by routine
"""
import argparse, collections, os, pickle, random, re, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sstorig, fuzz, compare, routines as R

class M(sstorig.Machine):
    def step(self):
        pc = self.r[7]
        mem = self.mem
        if mem[pc] == 0o134 and mem[pc + 1] == 0:
            r4 = self.r[4]
            self.hits[(r4, mem[r4] | mem[r4 + 1] << 8, mem[r4 + 2] | mem[r4 + 3] << 8)] += 1
        sstorig.R.Machine.step(self)

def run(lines, hits, t=65536 * 7 + 1234):
    scr = ['g %d' % t] + compare.keys(lines)
    m = M(scr)
    m.hits = hits
    try:
        for _ in range(400_000_000): m.step()
    except (sstorig.Stop, sstorig.R.Halt):
        pass

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('-n', type=int, default=20)
    ap.add_argument('-s', type=int, default=1)
    ap.add_argument('-l', type=int, default=80)
    ap.add_argument('-o', default=os.path.join(HERE, 'cover.pkl'))
    ap.add_argument('-a', action='store_true', help='add to the saved counts')
    ap.add_argument('--scen', type=int, default=0, help='also the scenarios of scen.py, this many times each')
    ap.add_argument('files', nargs='*')
    a = ap.parse_args()
    hits = collections.Counter()
    if a.a and os.path.exists(a.o): hits = pickle.load(open(a.o, 'rb'))
    if a.scen:
        import scen, tempfile
        starts = {}
        for name, (st, ch, lines) in scen.SCEN.items():
            if st not in starts: starts[st] = scen.freeze(scen.START[st])
            data = scen.patch(starts[st], ch(starts[st]) if callable(ch) else ch)
            for k in range(a.scen):
                with tempfile.TemporaryDirectory() as d:
                    open(os.path.join(d, 'S.'), 'wb').write(data)
                    m = M(['g %d' % (65536 * 7 + 1234 + 977 * k)] + compare.keys(['FROZEN', 'S'] + lines), files=d)
                    m.hits = hits
                    try:
                        for _ in range(400_000_000): m.step()
                    except (sstorig.Stop, sstorig.R.Halt):
                        pass
    if a.files:
        for f in a.files: run(open(f).read().split('\n'), hits)
    elif not a.scen:
        for i in range(a.n):
            r = random.Random(a.s * 100000 + i)
            run(fuzz.script(r, a.l), hits)
    pickle.dump(hits, open(a.o, 'wb'))
    report(hits)

def report(hits):
    segs = {s[0]: R.segmem(s[0]) for s in R.SEGS}
    seen = collections.defaultdict(set)      # seg -> addresses
    for (r4, w0, w1) in hits:
        for name, (mem, lo, hi) in segs.items():
            if lo <= r4 < hi and (mem[r4] | mem[r4 + 1] << 8) == w0 and (mem[r4 + 2] | mem[r4 + 3] << 8) == w1:
                seen[name].add(r4)
    seg = rt = None
    total = run_ = 0
    out = collections.OrderedDict()
    allr = os.path.join(HERE, 'allr.txt')
    if not os.path.exists(allr):                      # decomp.py -r all, made once
        with open(allr, 'w') as f:
            subprocess.run([sys.executable, os.path.join(HERE, 'decomp.py'), '-r', 'all'], stdout=f, check=True)
    for line in open(allr):
        m = re.match(r'==== (\S+) (\S+) at', line)
        if m:
            seg, rt = m.group(1), m.group(2); out[rt] = []
            continue
        m = re.match(r'([0-7]{6}) (.*)', line)
        if m:
            a = int(m.group(1), 8); total += 1
            if a in seen[seg]: run_ += 1
            else: out[rt].append('%06o %s' % (a, m.group(2).strip()))
    for rt, l in out.items():
        if l:
            print('==== %s: %d not run' % (rt, len(l)))
            for s in l: print('   ', s[:150])
    print('statements run: %d of %d' % (run_, total))

if __name__ == '__main__':
    main()
