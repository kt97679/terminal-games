#!/usr/bin/env python3
"""chain.py - the citation's start: SST.SAV to its .CHAIN to DK:PLAQUE.SAV, and sst.sh to its PLAQUE.

The scenarios of scen.py start from a thawed game, and neither program gives a plaque for a thawed game (the
mark NOPLAQ at 6634, set by CHOOSE's FROZEN). Here the original's is cleared at each key it reads, and sst.sh runs from
a copy that does not set it; so both go on to the citation. The original is stopped at its .CHAIN (EMT 374,
code 10): what it leaves for PLAQUE.SAV at 500-522 is printed - the program's name in RAD50, the score, the
Klingons killed per stardate (a REAL), the skill. sst.sh is typed the same lines and a name: its output must be
the original's up to the .CHAIN, and its citation (PLAQUE.TXT) must show the numbers the original passes.

    python3 chain.py [NAME...]       scen.py's wins: emeritus (win5c) and expert (win4, said YES to)
"""
import os, re, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import scen, compare, sstorig

R50 = ' ABCDEFGHIJKLMNOPQRSTUVWXYZ$.?0123456789'
SCEN = dict(scen.SCEN, win4y=(scen.SCEN['win4'][0], scen.SCEN['win4'][1], ['PHASERS 500', 'YES', 'YES']))
CAPTAIN = 'JAMES T. KIRK'


def r50(w):
    return R50[w // 1600] + R50[w // 40 % 40] + R50[w % 40]


class Chained(Exception):
    pass


class Machine(sstorig.Machine):
    def key(self):
        self.mem[0o6634] = self.mem[0o6635] = 0
        return super().key()

    def emt(self, code):
        if code == 0o374 and self.r[0] >> 8 == 0o10:
            self.area = [self.rw(a) for a in range(0o500, 0o524, 2)]
            raise Chained()
        return super().emt(code)


def original(data, lines, t):
    scr = ['g %d' % t] + compare.keys(['FROZEN', 'S'] + lines)
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, 'S.'), 'wb').write(data)
        m = Machine(scr, files=d)
        m.area = None
        try:
            for _ in range(400_000_000): m.step()
        except (Chained, sstorig.Stop, sstorig.R.Halt):
            pass
        return bytes(m.term.out), m.area


def bash(data, lines, t, sh):
    scr = ['g %d' % t] + compare.keys(['FROZEN', 'S'] + lines + [CAPTAIN])
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, 'S.TRK'), 'wb').write(data + bytes(2560 - len(data)))
        p = subprocess.run(['bash', sh], input=('\n'.join(scr) + '\n').encode(), capture_output=True,
                           env=dict(os.environ, SST_TEST='1'), cwd=d, timeout=3000)
        f = os.path.join(d, 'PLAQUE.TXT')
        return p.stdout, open(f).read() if os.path.exists(f) else ''


def main(names):
    src = open(compare.SH).read()
    mark = "            NOPLAQ=-1\n            return 1\n"
    if src.count(mark) != 1: sys.exit('chain.py: the FROZEN branch of CHOOSE is not where it was')
    bad = 0
    with tempfile.NamedTemporaryFile('w', suffix='.sh') as f:
        f.write(src.replace(mark, "            return 1\n")); f.flush()
        starts = {}
        for name in names:
            st, ch, lines = SCEN[name]
            if st not in starts: starts[st] = scen.freeze(scen.START[st])
            data = scen.patch(starts[st], ch(starts[st]) if callable(ch) else ch)
            t = 65536 * 7 + 1234
            out, area = original(data, lines, t)
            if area is None:
                bad += 1; print('%s: the original did not chain' % name); continue
            sc = area[4] - (area[4] >> 15 << 16)
            pd = scen.f2py(area[5] << 16 | area[6])
            print('%s: .CHAIN to %s:%s%s.%s - score %d, Klingons per stardate %.4f, skill %d' %
                  (name, r50(area[0]), r50(area[1]), r50(area[2]), r50(area[3]), sc, pd, area[7]))
            sh, plq = bash(data, lines, t, f.name)
            ok = sh.startswith(out)
            want = {'YOUR SCORE:': str(sc), 'KLINGONS PER STARDATE:': '%d.%02d' % (int(pd), int(pd * 100) % 100),
                    'LEVEL': {4: 'EXPERT', 5: 'EMERITUS'}.get(area[7], '')}
            for k, v in want.items():
                m = re.search(r'(\S*) *' + re.escape(k) + r' *(\S*)', plq)
                got = (m.group(2) if k != 'LEVEL' else m.group(1)) if m else None
                if got != v:
                    ok = False; print('  the citation: %s %r, the original passed %r' % (k, got, v))
            print('  sst.sh: %s' % ('the same output up to it, and the citation shows them' if ok else
                                    'DIFFERS at byte %d' % compare.first_diff(out, sh)))
            bad += not ok
    return bad


if __name__ == '__main__':
    sys.exit(1 if main(sys.argv[1:] or ['win5c', 'win4y']) else 0)
