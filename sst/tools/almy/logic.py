#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""logic.py - almy.sh's arithmetic against the C's: Almy's C computes in doubles, with the C library's rand() and
libm; almy.sh in integers of millionths and billionths, with glibc's rand() rebuilt. Python's floats are those
doubles and its math is that libm, so the C's formulas are written here in Python, line for line, and almy.sh -T
must give what they give:

  math     sqrt, sin and cos, atan2, log, exp, pow against Python's math (to about 1e-9)
  rand     rand() after srand(), against the C library's own (through ctypes; skipped where it is not glibc)
  setup    choose(), setup() and newqad() of 270 tournament games (csim.py): the galaxy, the bases, the
           commanders, the planets, the quadrant, the enemies' energies and distances, the times of the events
  tracks   1500 torpedo tracks, as the C types them, aimed at a sector, with and without the random deviation
  moves    1200 moves (automatic to a sector, to a quadrant and sector, manual): where the ship ends
  phasers  automatic phasers on 1 to 4 Klingons, then the hits typed and the energies left: the C's numbers
  attack   the Klingons' phaser attacks, critical hits and all: the hits typed, the energy and shields left
  texts    every message of the C's source (sst/tools/almy/c, sh fetch.sh) is in almy.sh, word for word

usage: logic.py [-q] [NAME...]      (-q: only the failures and the summary)
"""
import ctypes
import ctypes.util
import glob
import math
import os
import random
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
SH = os.path.abspath(os.environ.get('SST_SH', os.path.join(HERE, '..', '..', 'almy.sh')))
S, T = 10 ** 6, 10 ** 9
QUIET = '-q' in sys.argv
results = []


def check(name, ok, info=''):
    results.append(bool(ok))
    if not ok or not QUIET:
        print('%s %-60s %s' % ('ok  ' if ok else 'FAIL', name, info), flush=True)


def sst(mode, data, *args):
    p = subprocess.run(['bash', SH, '-T', mode] + list(args), input=data, capture_output=True, text=True,
                       timeout=1800)
    return p.stdout, p.stderr


def evals(lines):
    out, err = sst('eval', '\n'.join(lines) + '\n')
    return out.split('\n@@\n'), err


def libc():
    name = ctypes.util.find_library('c')
    try:
        lib = ctypes.CDLL(name or 'libc.so.6')
        lib.gnu_get_libc_version
        return lib
    except (OSError, AttributeError):
        return None


def t_math():
    random.seed(1)
    cases = []
    for _ in range(300):
        cases += [('sqrt', random.randint(0, 200 * S)), ('trig', random.randint(-15 * T, 15 * T)),
                  ('atan2', random.randint(-80 * S, 80 * S), random.randint(-80 * S, 80 * S)),
                  ('ln', random.randint(1, 10 ** 12)), ('exp', random.randint(-30 * T, 20 * T)),
                  ('pow', random.randint(S // 100, 20000 * S), random.randint(-2 * T, 2 * T))]
    out, err = sst('math', '\n'.join(' '.join(map(str, c)) for c in cases) + '\n')
    worst = {}
    for c, o in zip(cases, out.split('\n')):
        op = c[0]
        want = {'sqrt': lambda: [math.sqrt(c[1] / S) * S],
                'trig': lambda: [math.sin(c[1] / T) * T, math.cos(c[1] / T) * T],
                'atan2': lambda: [math.atan2(c[1], c[2]) * T],
                'ln': lambda: [math.log(c[1] / T) * T],
                'exp': lambda: [math.exp(c[1] / T) * T],
                'pow': lambda: [(c[1] / S) ** (c[2] / T) * S]}[op]()
        for g, w in zip(map(int, o.split()), want):
            e = abs(g - w) / max(2.0, 3e-8 * abs(w)) if op in ('exp', 'pow') else abs(g - w) / (S if op == 'sqrt' else T)
            worst[op] = max(worst.get(op, 0), e)
    limit = {'sqrt': 1e-6, 'trig': 1e-8, 'atan2': 1e-8, 'ln': 3e-8, 'exp': 1, 'pow': 1}   # exp, pow: 3e-8, or 2 units
    for op in limit:
        check('math: %s, 300 values' % op, op in worst and worst[op] <= limit[op],
              'worst error %.2g' % worst.get(op, -1))
    check('math: no errors from bash', not err, err[:200])


def t_rand():
    lib = libc()
    if lib is None:
        check('rand: (no glibc here to compare with)', True)
        return
    for seed in (1, 42, 123456789, 2 ** 31 + 5, 0):
        lib.srand(ctypes.c_uint(seed))
        want = [lib.rand() for _ in range(400)]
        out, _ = sst('rand', '%d 400\n' % seed)
        check('rand: srand(%d), 400 numbers as glibc rand()' % seed, list(map(int, out.split())) == want)


def t_setup():
    from csim import setup
    if libc() is None:
        check('setup: (no glibc here)', True)
        return
    names = {1: 'short', 2: 'medium', 4: 'long', 'k': {1: 'novice', 2: 'fair', 3: 'good', 4: 'expert', 5: 'emeritus'}}
    n = bad = 0
    first = ''
    for t in range(1, 31):
        for length in (1, 2, 4):
            for skill in (1, 3, 5):
                want = setup(t, length, skill)
                out, err = sst('setup', 'tournament %d\n%s %s\nx\n' % (t, names[length], names['k'][skill]))
                got = out.strip().split('\n')[-11:]
                n += 1
                same = len(got) == len(want)
                for w, g in zip(want, got):
                    ws, gs = w.split(), g.replace(' 100000000000000000', ' FAR').split()
                    if len(ws) != len(gs):
                        same = False
                        continue
                    for a, b in zip(ws, gs):
                        for x, y in zip(a.split(','), b.split(',')):
                            if x != y and not (re.fullmatch(r'-?\d+', x) and re.fullmatch(r'-?\d+', y)
                                               and abs(int(x) - int(y)) <= 2):
                                same = False
                if not same or err:
                    bad += 1
                    first = first or 'tournament %d %s %s' % (t, names[length], names['k'][skill])
    check('setup: %d tournament games dealt as the C deals them' % n, bad == 0, first)


def ctrack(sx, sy, tx, ty, r):
    deltx = 0.1 * (ty - sy)
    delty = 0.1 * (sx - tx)
    course = 1.90985932 * math.atan2(deltx, delty)
    angle = (15.0 - (course + 0.25 * r)) * 0.5235988
    dx, dy = -math.sin(angle), math.cos(angle)
    big = max(abs(dx), abs(dy))
    dx, dy = dx / big, dy / big
    x, y, out = float(sx), float(sy), ''
    for step in range(1, 16):
        x += dx
        if not 1 <= int(x + 0.5) <= 10:
            break
        y += dy
        if not 1 <= int(y + 0.5) <= 10:
            break
        if step in (4, 9):
            out += '\n'
        out += '%.1f - %.1f   ' % (x, y)
    return out + '\nTorpedo missed.\n'


def t_tracks():
    random.seed(7)
    cases = []
    while len(cases) < 1500:
        sx, sy, tx, ty = (random.randint(1, 10) for _ in range(4))
        if (sx, sy) != (tx, ty):
            cases.append((sx, sy, tx, ty, random.choice([0, 0, random.randint(-500000000, 500000000),
                                                          random.randint(-50000000, 50000000)])))
    outs, err = evals(['chew; sectx=%d secty=%d; for ((i=17;i<171;i++)); do quad[i]=$IHDOT; done; '
                       'targetcheck %d %d; torpedo $COURSE %d %d %d' % (sx, sy, tx * S, ty * S, k, sx, sy)
                       for sx, sy, tx, ty, k in cases])
    bad = [c for c, o in zip(cases, outs) if o.strip('\n') != ctrack(c[0], c[1], c[2], c[3], c[4] / 1e9).strip('\n')]
    check('tracks: %d torpedo tracks typed as the C types them' % len(cases), not bad and not err,
          str(bad[:1]) + err[:100])


def cmove(qx, qy, sx, sy, mode, a):
    if mode == 'automatic':
        if len(a) == 4:
            irowq, icolq, irows, icols = (int(v + 0.5) for v in a)
        else:
            irowq, icolq = qx, qy
            irows, icols = (int(v + 0.5) for v in a)
        dx, dy = icolq - qy + 0.1 * (icols - sy), qx - irowq + 0.1 * (sx - irows)
    else:
        dx, dy = a
    if dx == 0 and dy == 0:
        return qx, qy, sx, sy
    dist = math.sqrt(dx * dx + dy * dy)
    direc = math.atan2(dx, dy) * 1.90985932
    if direc < 0.0:
        direc += 12.0
    angle = (15.0 - direc) * 0.5235988
    ddx, ddy = -math.sin(angle), math.cos(angle)
    big = max(abs(ddx), abs(ddy))
    ddx, ddy = ddx / big, ddy / big
    x, y, ix, iy = float(sx), float(sy), sx, sy
    for _ in range(int(10.0 * dist * big + 0.5)):
        x += ddx
        y += ddy
        ix, iy = int(x + 0.5), int(y + 0.5)
        if not (1 <= ix <= 10 and 1 <= iy <= 10):
            x, y = 10 * (qx - 1) + sx, 10 * (qy - 1) + sy
            ix, iy = int(x + 10.0 * dist * big * ddx + 0.5), int(y + 10.0 * dist * big * ddy + 0.5)
            while True:
                kink = False
                if ix <= 0:
                    ix, kink = -ix + 1, True
                if iy <= 0:
                    iy, kink = -iy + 1, True
                if ix > 80:
                    ix, kink = 161 - ix, True
                if iy > 80:
                    iy, kink = 161 - iy, True
                if not kink:
                    break
            qx, qy = (ix + 9) // 10, (iy + 9) // 10
            return qx, qy, ix - 10 * (qx - 1), iy - 10 * (qy - 1)
    return qx, qy, ix, iy


def t_moves():
    random.seed(11)
    cases = []
    for _ in range(1200):
        q = [random.randint(1, 8), random.randint(1, 8), random.randint(1, 10), random.randint(1, 10)]
        r = random.random()
        if r < 0.35:
            m = ('automatic', [random.randint(1, 10), random.randint(1, 10)])
        elif r < 0.7:
            m = ('automatic', [random.randint(1, 8), random.randint(1, 8), random.randint(1, 10), random.randint(1, 10)])
        elif r < 0.85:
            m = ('manual', [round(random.uniform(-3, 3), 1), round(random.uniform(-3, 3), 1)])
        else:
            m = ('manual', [random.choice([-1, 1]) * random.choice([0.05, 0.15, 0.25, 0.35, 0.45, 1.5, 2.5]),
                            random.choice([0, 0.1, -0.2, 0.35])])
        cases.append(q + list(m))
    outs, err = evals(["chew; nkinks=0; for ((i=17;i<171;i++)); do quad[i]=$IHDOT; done; nenhere=0 ithere=0 "
                       "iattak=0 landed=-1 alldone=0; quadx=%d quady=%d sectx=%d secty=%d; future[2]=$FAR; Time=$S; "
                       "d_date=0; LINE='%s %s' LP=0; getcd 0 0; if ((direc != -T)); then lmove > /dev/null; fi; "
                       "echo; echo P $quadx $quady $sectx $secty" % (qx, qy, sx, sy, m, ' '.join(map(str, a)))
                       for qx, qy, sx, sy, m, a in cases])
    bad = []
    for c, o in zip(cases, outs):
        p = [ln for ln in o.split('\n') if ln.startswith('P ')]
        if not p or tuple(map(int, p[-1].split()[1:])) != cmove(*c):
            bad.append(c)
    check('moves: %d moves end where the C ends them' % len(cases), not bad and not err, str(bad[:1]) + err[:100])


class Crand:
    def __init__(self, lib, seed):
        self.lib = lib
        lib.srand(ctypes.c_uint(seed))

    def __call__(self):
        return self.lib.rand() / (1.0 + 2147483647)


def phasers_c(rand, rpow, ens):
    """the C's AUTOMATIC phasers and hittem(): ens [(x, y, kpower, kdist)] -> the lines typed, extra"""
    hits, powrem, extra = [], rpow, 0.0
    for _, _, kp, kd in ens:
        h = 0.0
        if powrem > 0:
            h = abs(kp) / (2.0 * math.pow(0.90, kd))
            over = (0.01 + 0.05 * rand()) * h
            temp = powrem
            powrem -= h + over
            if powrem <= 0 and temp < h:
                h = temp
            if powrem <= 0:
                over = 0.0
            extra += over
        hits.append(h)
    if powrem > 0.0:
        extra += powrem
    out, alive = [], list(ens)
    kk = 0
    for k in range(len(ens)):
        wham = hits[k]
        if wham == 0:
            kk += 1
            continue
        x, y, kpini, kd = alive[kk]
        hit = wham * math.pow(0.9 + 0.01 * rand(), kd)
        kp = min(abs(kpini), 2.0 * hit)
        kpow = kpini - (-kp if kpini < 0 else kp)
        out.append(('%.2f unit hit on ' % hit if hit > 0.005 else 'Very small hit on ') + 'Klingon at Sector %d - %d' % (x, y))
        if kpow == 0:
            out.append('***Klingon at Sector %d - %d destroyed.' % (x, y))
            del alive[kk]
            continue
        if kpow > 0 and rand() >= 0.9 and kpow <= (0.4 + 0.4 * rand()) * kpini:
            out.append('***Mr. Spock-  "Captain, the vessel at Sector %d - %d' % (x, y))
            kpow = -kpow
        alive[kk] = (x, y, kpow, kd)
        kk += 1
    return out, extra


def t_phasers():
    lib = libc()
    if lib is None:
        check('phasers: (no glibc here)', True)
        return
    random.seed(5)
    cases, lines = [], []
    for n in range(300):
        k = random.randint(1, 4)
        cells = random.sample([(i, j) for i in range(1, 11) for j in range(1, 11) if (i, j) != (5, 5)], k)
        ens = sorted([(i, j, round(random.uniform(250, 1500), 3), math.sqrt((5 - i) ** 2 + (5 - j) ** 2))
                      for i, j in cells], key=lambda e: e[3])
        rpow = random.choice([200, 500, 900, 1500, 2400])
        seed = 1000 + n
        cases.append((seed, rpow, ens))
        setk = ' '.join('kx[%d]=%d ky[%d]=%d kpower[%d]=%d quad[%d]=$IHK; dist_t %d %d; kdist[%d]=$R kavgd[%d]=$R;'
                        % (m, i, m, j, m, round(p * S), i * 16 + j, 5 - i, 5 - j, m, m)
                        for m, (i, j, p, _) in enumerate(ens, 1))
        lines.append('chew; for ((i=17;i<171;i++)); do quad[i]=$IHDOT; done; for ((i=0;i<=15;i++)); do damage[i]=0; done; '
                     'sectx=5 secty=5 quad[85]=$IHE ship=$IHE; '
                     'skill=3 damfac=$((3*S/2)) d_remkl=99 d_remcom=0 d_remres=$((1000*S)) energy=$((5000*S)) '
                     'inshld=$((2500*S)) shldup=0 condit=$IHRED alldone=0 nenhere=%d klhere=%d ithere=0; %s srand %d; '
                     "LINE='%d' LP=0; phasers" % (len(ens), len(ens), setk, seed, rpow))
    outs, err = evals(lines)
    bad = None
    for (seed, rpow, ens), o in zip(cases, outs):
        want, extra = phasers_c(Crand(lib, seed), rpow, ens)
        got = [ln.rstrip() for ln in o.split('\n') if re.search(r'unit hit on|Very small hit|destroyed\.$|Mr\. Spock', ln)]
        if extra > 0:
            want.append('%.2f expended on empty space.' % extra)
            got += [ln.rstrip() for ln in o.split('\n') if 'expended on' in ln]
        if got != want and bad is None:
            bad = (seed, rpow, ens, want, got)
    check('phasers: 300 automatic phaser shots, the C\'s hits, deaths and losses', bad is None and not err,
          str(bad)[:300] + err[:100])


def attack_c(rand, skill, ens, energy, shield, inshld, shldup, damage, iscraft):
    """the C's attack(0) with phasers only (no movement, no torpedoes): the lines of hits, energy, shield"""
    ndevice, damfac = 15, 0.5 * skill
    out = []
    names = ['', 'S. R. Sensors', 'L. R. Sensors', 'Phasers', 'Photon Tubes', 'Life Support', 'Warp Engines',
             'Impulse Engines', 'Shields', 'Subspace Radio', 'Shuttle Craft', 'Computer', 'Transporter',
             'Shield Control', 'Death Ray', 'D. S. Probe']

    def fry(hit):
        nonlocal shldup
        if hit < (275.0 - 25.0 * skill) * (1.0 + 0.5 * rand()):
            return
        ncrit = 1.0 + hit / (500.0 + 100.0 * rand())
        s = '***CRITICAL HIT--'
        cdam, ktr, l = [0], 1, 1
        while l <= ncrit:
            while True:
                j = int(ndevice * rand() + 1.0)
                if not (damage[j] < 0.0 or (j == 10 and iscraft != 1) or j == 14):
                    break
            cdam.append(j)
            damage[j] += (hit * damfac) / (ncrit * (75.0 + 25.0 * rand()))
            if l > 1:
                if j in cdam[1:l]:
                    l += 1
                    continue
                ktr += 1
                s += '\n' if ktr == 3 else ''
                s += ' and '
            s += names[j]
            l += 1
        out.extend((s + ' damaged.').split('\n'))
        if damage[8] and shldup:
            out.append('***Shields knocked down.')
            shldup = 0
    hitmax = hittot = 0.0
    for e in ens:
        rand()
        dustfac = 0.8 + 0.05 * rand()
        hit = e[2] * math.pow(dustfac, e[3])
        e[2] *= 0.75
        if shldup:
            propor = max(shield / inshld, 0.1)
            hitsh = propor * 1.0 * hit + 1.0
            shield -= min(0.8 * hitsh, shield)
            hit -= hitsh
            if propor > 0.1 and hit < 0.005 * energy:
                continue
        out.append('%.2f unit hit' % hit)
        hitmax, hittot = max(hitmax, hit), hittot + hit
        fry(hit)
        energy -= hit
    return out, energy, shield


def t_attack():
    lib = libc()
    if lib is None:
        check('attack: (no glibc here)', True)
        return
    random.seed(9)
    cases, lines = [], []
    for n in range(300):
        k = random.randint(1, 4)
        cells = random.sample([(i, j) for i in range(1, 11) for j in range(1, 11) if (i, j) != (5, 5)], k)
        ens = sorted([[i, j, round(random.uniform(250, 1500), 3), math.sqrt((5 - i) ** 2 + (5 - j) ** 2)]
                      for i, j in cells], key=lambda e: e[3])
        skill, shldup = random.choice([3, 4]), random.choice([0, 1])
        shield = random.choice([2500.0, 1200.0, 150.0])
        seed = 5000 + n
        cases.append((seed, skill, ens, shldup, shield))
        setk = ' '.join('kx[%d]=%d ky[%d]=%d kpower[%d]=%d quad[%d]=$IHK; dist_t %d %d; kdist[%d]=$R kavgd[%d]=$R;'
                        % (m, i, m, j, m, round(p * S), i * 16 + j, 5 - i, 5 - j, m, m)
                        for m, (i, j, p, _) in enumerate(ens, 1))
        lines.append('chew; for ((i=17;i<171;i++)); do quad[i]=$IHDOT; done; for ((i=0;i<=15;i++)); do damage[i]=0; done; '
                     'sectx=5 secty=5 quad[85]=$IHE ship=$IHE iscraft=1; skill=%d damfac=$((%d*S/2)) energy=$((5000*S)) '
                     'shield=%d inshld=$((2500*S)) shldup=%d shldchg=0 condit=$IHRED alldone=0 nenhere=%d klhere=%d '
                     'ithere=0 neutz=0 comhere=0 ishere=0 torps=10 justin=1; %s srand %d; attack 0; echo; '
                     'echo E $energy $shield' % (skill, skill, round(shield * S), shldup, len(ens), len(ens), setk, seed))
    outs, err = evals(lines)
    bad = None
    for (seed, skill, ens, shldup, shield), o in zip(cases, outs):
        damage = [0.0] * 16
        want, energy, shield2 = attack_c(Crand(lib, seed), skill, [list(e) for e in ens], 5000.0, shield, 2500.0,
                                         shldup, damage, 1)
        got = [ln.rstrip() for ln in o.split('\n') if re.match(r'[\d.]+ unit hit|\*\*\*CRITICAL|\s+and |\*\*\*Shields kn', ln)]
        got = [re.sub(r' (on the|from) .*', '', g) for g in got]
        e = [ln for ln in o.split('\n') if ln.startswith('E ')]
        ok = got == want and e and abs(int(e[-1].split()[1]) / S - energy) < 3e-5 and \
            abs(int(e[-1].split()[2]) / S - shield2) < 3e-5
        if not ok and bad is None:
            bad = (seed, skill, ens, shldup, shield, want, got, e, energy, shield2)
    check('attack: 300 Klingon phaser attacks, the C\'s hits, criticals, energy, shields', bad is None and not err,
          str(bad)[:400] + err[:100])


def unifdef(src):
    """the C without what Almy's options leave out (CLOAKING, CAPTURE, SCORE, DEBUG) and the DOS/Windows lines"""
    out, stack = [], []
    for line in src.split('\n'):
        m = re.match(r'\s*#\s*(ifdef|ifndef|if|else|endif)\b\s*(\S*)', line)
        if m:
            kw, sym = m.groups()
            if kw in ('ifdef', 'ifndef', 'if'):
                known = kw != 'if' and sym in ('DEBUG', 'SCORE', 'CLOAKING', 'CAPTURE', 'MSDOS', 'WINDOWS')
                stack.append((known, kw == 'ifndef' if known else True))
                continue
            if kw == 'else':
                known, keep = stack[-1]
                stack[-1] = (known, not keep if known else keep)
                continue
            stack.pop()
            continue
        if all(keep for _, keep in stack):
            out.append(line)
    return '\n'.join(out)


def t_texts():
    files = sorted(glob.glob(os.path.join(HERE, 'c', '*.c')))
    if not files:
        check('texts: (no C source: sh sst/tools/almy/fetch.sh)', True)
        return
    sh = open(SH).read()
    pieces = []
    for m in re.finditer(r"\$'((?:[^'\\]|\\.)*)'|'([^']*)'|\"((?:[^\"\\]|\\.)*)\"", sh):
        if m.group(1) is not None:
            pieces.append(m.group(1).replace("\\'", "'").replace('\\n', '\n'))
        elif m.group(2) is not None:
            pieces.append(m.group(2))
        else:
            pieces.append(re.sub(r'\\(.)', r'\1', m.group(3)))
    blob = '\x00'.join(pieces) + '\x00' + sh.replace("'\"'\"'", "'") + '\x00' + sh.replace('\\"', '"').replace('\\`', '`')
    missing, n = [], 0
    for f in files:
        src = unifdef(open(f, encoding='latin-1').read().replace('\r', ''))
        src = re.sub(r'//.*', '', src)
        src = re.sub(r'/\*.*?\*/', '', src, flags=re.S)
        for m in re.finditer(r'(?:prout|proutn|prouts|printf)\s*\(((?:\s*"(?:[^"\\]|\\.)*")+)', src):
            s = ''.join(re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1)))
            s = s.encode().decode('unicode_escape')
            if 'Hit %g energy' in s:   # Almy's debugging, left out
                continue
            for part in re.split(r'%[-0-9.*]*[a-z%]', s):
                for line in part.split('\n'):
                    line = line.strip()
                    if len(line) >= 4:
                        n += 1
                        if line not in blob and line.replace('\x1b', '\\e') not in blob:
                            missing.append(line)
    check('texts: the %d messages of the C are in almy.sh' % n, not missing, str(missing[:3]))


TESTS = {'math': t_math, 'rand': t_rand, 'setup': t_setup, 'tracks': t_tracks, 'moves': t_moves,
         'phasers': t_phasers, 'attack': t_attack, 'texts': t_texts}

if __name__ == '__main__':
    names = [a for a in sys.argv[1:] if not a.startswith('-')] or list(TESTS)
    for name in names:
        TESTS[name]()
    print('%d of %d checks passed' % (sum(results), len(results)))
    sys.exit(0 if all(results) else 1)
