#!/usr/bin/env python3
"""bot.py - a player for the original (sstorig.py) that looks at what it prints: it scans, fights, travels to
the Klingons, uses planets, bases, the computer, rests... with random choices on the way. Each game's lines
are then typed into sst.sh (compare.py) and the outputs compared.

    bot.py [-n N] [-s SEED] [-m MAXLINES] [-k]       -k: keep going after a difference
"""
import argparse, os, random, re, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sstorig, compare


class Bot:
    def __init__(self, r, maxlines):
        self.r = r
        self.lines = []
        self.maxlines = maxlines
        self.grid = None            # the last SRSCAN: {(x, y): ch}
        self.ship = None
        self.quad = None
        self.energy = 5000.0
        self.torps = 10
        self.stale = True
        self.lr = {}                # quadrant -> LRSCAN number
        self.pw = 'PW'
        self.plan = []              # lines queued
        self.games = 0

    # ---- what the original printed --------------------------------------------------------------------------
    def parse(self, text):
        m = None
        for m in re.finditer(r'\n   1 2 3 4 5 6 7 8 9 10\n((?: ?\d+ [^\n]*\n){10})', text):
            pass
        if m:
            g = {}
            for row in m.group(1).split('\n')[:10]:
                n = int(row[:2]); cells = row[3:23]
                for c in range(10):
                    ch = cells[2 * c] if 2 * c < len(cells) else ' '
                    g[(n, c + 1)] = ch
            self.grid = g
            self.ship = next((k for k, v in g.items() if v in 'EF'), None)
            self.stale = False
        for m in re.finditer(r'POSITION +(\d) - (\d), (\d+) - (\d+)', text):
            self.quad = (int(m.group(1)), int(m.group(2)))
        for m in re.finditer(r'ENERGY +(-?[\d.]+)', text):
            try: self.energy = float(m.group(1))
            except ValueError: pass
        for m in re.finditer(r'TORPEDOES +(\d+)', text):
            self.torps = int(m.group(1))
        for m in re.finditer(r'L\. R\. SCAN FOR QUADRANT (\d) - (\d)\n((?:[^\n]*\n){3})', text):
            qx, qy = int(m.group(1)), int(m.group(2))
            for i, row in enumerate(m.group(3).split('\n')[:3]):
                for j, v in enumerate(row.split()[:3]):
                    if v.isdigit(): self.lr[(qx + i - 1, qy + j - 1)] = int(v)

    def where(self, ch):
        return [k for k, v in (self.grid or {}).items() if v in ch]

    def free_near(self, p):
        out = []
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                q = (p[0] + dx, p[1] + dy)
                if q != p and 1 <= q[0] <= 10 and 1 <= q[1] <= 10 and self.grid.get(q) == '.':
                    out.append(q)
        return out

    # ---- the next line ------------------------------------------------------------------------------------------
    def answer(self, text):
        tail = text[-300:]
        r = self.r
        if tail.endswith('COMMAND ? '):
            return self.command(text)
        if 'REGULAR, TOURNAMENT, OR FROZEN' in tail:
            return 'TOURNAMENT %d' % r.randint(1, 32000) if r.random() < 0.85 else 'REGULAR'
        if 'TYPE IN NAME OR NUMBER OF TOURNAMENT' in tail:
            return str(r.randint(1, 999))
        if 'SHORT, MEDIUM OR LONG' in tail:
            return r.choice(['SHORT', 'SHORT', 'MEDIUM', 'LONG'])
        if 'NOVICE, FAIR, GOOD, EXPERT OR EMERITUS' in tail:
            return r.choice(['NOVICE', 'FAIR', 'GOOD', 'EXPERT', 'EMERITUS'])
        if 'SECRET PASSWORD' in tail:
            self.pw = r.choice(['PW', 'SECRET', 'KIRK'])
            return self.pw
        if 'PLAY AGAIN' in tail:
            self.games += 1
            return 'YES' if r.random() < 0.3 and len(self.lines) < self.maxlines * 0.7 else 'NO'
        if 'ENTER-CORRECT-PASSWORD' in tail[-200:]:
            return self.pw if r.random() < 0.8 else 'WRONG'
        if 'MANUAL OR AUTOMATIC' in tail[-60:]:
            return r.choice(['MANUAL', 'AUTOMATIC', 'AUTO', 'M'])
        if 'X AND Y DISPLACEMENTS' in tail[-60:]:
            return '%.1f %.1f' % (r.uniform(-3, 3), r.uniform(-3, 3))
        if 'DESTINATION QUADRANT AND/OR SECTOR' in tail[-60:]:
            return '%d %d' % (r.randint(1, 10), r.randint(1, 10))
        if 'NUMBER OF TORPEDOES TO FIRE' in tail[-80:]:
            return str(r.randint(1, 3))
        if 'TARGET SECTOR' in tail[-80:] or 'TARGETS' in tail[-80:]:
            ks = self.where('KCSR') or [(r.randint(1, 10), r.randint(1, 10))]
            return ' '.join('%d %d' % r.choice(ks) for _ in range(r.randint(1, 3)))
        if 'UNITS TO FIRE' in tail[-80:] or 'ENERGY AVAILABLE' in tail[-80:]:
            return r.choice([str(r.randint(20, 900)), str(r.randint(20, 300)), 'NO', ''])
        if 'ENERGY TO TRANSFER TO SHIELDS' in tail[-80:]:
            return str(r.randint(-800, 1200))
        if 'DO YOU WISH TO CHANGE SHIELD ENERGY' in tail[-80:] or 'DO YOU WANT THEM' in tail[-80:]:
            return r.choice(['YES', 'NO', 'TRANSFER', 'UP', 'DOWN'])
        if 'TIME OR ARRIVAL DATE' in tail[-60:]:
            return r.choice(['NO', '%.1f' % r.uniform(0.2, 5)])
        if 'WARP FACTOR-' in tail[-40:] or 'NEW WARP FACTOR TO TRY' in tail[-40:]:
            return r.choice(['%.1f' % r.uniform(1, 10), 'NO', ''])[:4] or 'NO'
        if 'HOW LONG' in tail[-60:] or 'NUMBER OF STARDATES' in tail[-60:]:
            return '%.2f' % r.uniform(0.1, 3)
        if 'FILE NAME' in tail[-40:]:
            return 'GAME'
        if 'REAL OR INTEGER' in tail[-40:]:
            return r.choice(['REAL', 'INTEGER'])
        if 'VARIABLE NUMBER' in tail[-40:]:
            return str(r.randint(1, 60))
        if 'AUTO-PAGING' in tail[-60:]:
            return r.choice(['NO', 'NO', 'YES'])
        if re.search(r'(\?|"|-)\s*\? $', tail) or tail.endswith(' ? '):
            # a yes-or-no question, or one the bot does not know
            if any(w in tail[-200:] for w in ('YES OR NO', 'SURE', 'WISE', 'DO YOU WANT', 'SHALL WE', 'RATHER')):
                return r.choice(['YES', 'NO', 'YES'])
            return r.choice(['YES', 'NO', '1', ''])
        return r.choice(['YES', 'NO', ''])

    def command(self, text):
        r = self.r
        if self.plan:
            return self.plan.pop(0)
        if self.stale or r.random() < 0.08:
            self.stale = False
            return r.choice(['SRSCAN', 'SRSCAN', 'STATUS', 'SRSCAN NO']) if r.random() < 0.9 else 'SRSCAN'
        odd = self.where('BP ?')
        if odd and self.ship and r.random() < 0.04 and self.torps:
            return 'PHOTONS 1 %d %d' % r.choice(odd)
        en = self.where('KCSR')
        if en and self.ship:
            k = r.random()
            if k < 0.35:
                return 'PHASERS %d' % r.randint(100, max(150, int(min(self.energy, 3000) * r.uniform(0.2, 0.8))))
            if k < 0.6 and self.torps:
                n = r.randint(1, min(3, self.torps))
                return 'PHOTONS %d ' % n + ' '.join('%d %d' % r.choice(en) for _ in range(n))
            if k < 0.68: return r.choice(['SHIELDS UP', 'SHIELDS DOWN', 'SHIELDS TRANSFER %d' % r.randint(-500, 800)])
            if k < 0.72: return 'PHASERS MANUAL ' + ' '.join(str(r.randint(0, 500)) for _ in en)
            if k < 0.74: return 'DEATHRAY'
            if k < 0.76: return 'DAMAGES'
            if k < 0.78: return r.choice(['HELP', 'ABANDON', 'DESTRUCT', 'REPORT'])
            if k < 0.85:
                self.stale = True
                return 'MOVE %.1f %.1f' % (r.uniform(-2, 2), r.uniform(-2, 2))
            if k < 0.9:
                self.stale = True
                return 'IMPULSE %.1f %.1f' % (r.uniform(-1, 1), r.uniform(-1, 1))
            if k < 0.94: return 'REST %.1f' % r.uniform(0.1, 1)
        planets = self.where('P')
        if planets and self.ship and r.random() < 0.6:
            p = planets[0]
            if abs(p[0] - self.ship[0]) <= 1 and abs(p[1] - self.ship[1]) <= 1:
                self.plan = r.choice([['ORBIT', 'SENSORS', 'TRANSPORT', 'MINE', 'TRANSPORT', 'CRYSTALS'],
                                      ['SENSORS', 'ORBIT', 'SHUTTLE', 'MINE', 'SHUTTLE', 'PLANETS', 'CRYSTALS'],
                                      ['ORBIT', 'TRANSPORT', 'SHUTTLE', 'TRANSPORT', 'SHUTTLE', 'MINE', 'TRANSPORT'],
                                      ['SENSORS', 'ORBIT', 'TRANSPORT', 'MINE', 'SHUTTLE', 'SHUTTLE', 'CRYSTALS',
                                       'CRYSTALS', 'REPORT']])
                self.plan = self.plan[:r.randint(2, len(self.plan))]
                return self.plan.pop(0)
            near = self.free_near(p)
            if near:
                self.stale = True
                t = r.choice(near)
                return 'MOVE A %d %d' % t
        bases = self.where('B')
        if bases and self.ship and (self.energy < 2500 or r.random() < 0.2):
            b = bases[0]
            if abs(b[0] - self.ship[0]) <= 1 and abs(b[1] - self.ship[1]) <= 1:
                return r.choice(['DOCK', 'DOCK', 'DOCK', 'ABANDON', 'HELP'])
            near = self.free_near(b)
            if near:
                self.stale = True
                return 'MOVE A %d %d' % r.choice(near)
        k = r.random()
        if k < 0.15: return 'LRSCAN'
        if k < 0.2: return r.choice(['CHART', 'DAMAGES', 'REPORT', 'REQUEST', 'PLANETS', 'COMMANDS', 'STATUS'])
        if k < 0.25: return r.choice(['REST %.1f' % r.uniform(0.2, 4), 'REST'])
        if k < 0.3: return 'WARP %.1f' % r.uniform(2, 9) if r.random() < 0.7 else 'WARP 10'
        if k < 0.33:
            return r.choice(['COMPUTER %d %d %d %d' % (r.randint(1, 8), r.randint(1, 8), r.randint(1, 10), r.randint(1, 10)),
                             'COMPUTER %d %d' % (r.randint(1, 10), r.randint(1, 10)), 'COMPUTER'])
        if k < 0.335: return r.choice(['HELP', 'ABANDON', 'DESTRUCT', 'DEBUG', 'FREEZE', 'TERMINATE'])
        self.stale = True
        if self.quad and self.lr and r.random() < 0.7:
            targets = [q for q, v in self.lr.items() if v // 100 > 0 and 1 <= q[0] <= 8 and 1 <= q[1] <= 8
                       and q != self.quad and v < 1000]
            if targets:
                q = r.choice(targets)
                return 'MOVE A %d %d %d %d' % (q[0], q[1], r.randint(1, 10), r.randint(1, 10))
        if r.random() < 0.5:
            return 'MOVE A %d %d %d %d' % (r.randint(1, 8), r.randint(1, 8), r.randint(1, 10), r.randint(1, 10))
        return r.choice(['MOVE %.1f %.1f', 'IMPULSE %.1f %.1f', 'MOVE M %.1f %.1f']) % (r.uniform(-4, 4), r.uniform(-4, 4))


class Driven(sstorig.Machine):
    def key(self):
        while True:
            k = self.take()
            if k is not None: return k
            if not self.k:
                if len(self.bot.lines) >= self.bot.maxlines: raise sstorig.Stop()
                text = self.term.out.decode('latin-1').replace('\r', '')
                self.bot.parse(text[self.seen:])
                self.seen = len(text)
                line = self.bot.answer(text)
                self.bot.lines.append(line)
                self.k = [c for c in line.encode('latin-1')] + [13]
            k = self.k.pop(0)
            self.typed(k - 32 if 0o141 <= k <= 0o172 else k)


def play(seed, maxlines, t=65536 * 7 + 1234):
    r = random.Random(seed)
    b = Bot(r, maxlines)
    with tempfile.TemporaryDirectory() as d:
        m = Driven(['g %d' % t], files=d)
        m.bot, m.seen = b, 0
        try:
            for _ in range(2_000_000_000): m.step()
        except (sstorig.Stop, sstorig.R.Halt):
            pass
    return b.lines, bytes(m.term.out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('-n', type=int, default=10)
    ap.add_argument('-s', type=int, default=1)
    ap.add_argument('-m', type=int, default=400)
    ap.add_argument('-k', action='store_true')
    a = ap.parse_args()
    os.makedirs(os.path.join(HERE, 'fail'), exist_ok=True)
    nd = 0
    for i in range(a.n):
        seed = a.s * 100000 + i
        lines, out = play(seed, a.m)
        b = compare.run_sh(['g %d' % (65536 * 7 + 1234)] + compare.keys(lines))
        d = compare.first_diff(out, b)
        tag = 'bot%d' % seed
        os.makedirs(os.path.join(HERE, 'games'), exist_ok=True)
        with open(os.path.join(HERE, 'games', tag + '.txt'), 'w') as f:
            f.write('\n'.join(lines) + '\n')
        if d < 0:
            print('%s same (%d lines, %d bytes)' % (tag, len(lines), len(out)))
        else:
            nd += 1
            print('%s DIFFERS at %d of %d' % (tag, d, len(out)))
            with open(os.path.join(HERE, 'fail', tag + '.txt'), 'w') as f:
                f.write('\n'.join(lines) + '\n')
            if not a.k: break
        sys.stdout.flush()
    print('%d of %d differ' % (nd, a.n))


if __name__ == '__main__':
    main()
