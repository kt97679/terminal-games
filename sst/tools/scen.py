#!/usr/bin/env python3
"""scen.py - games started from a state set by hand: a game frozen by the original (FREEZE), its COMMON changed
word by word, thawed by both programs (FROZEN) and played on with the same lines; the outputs compared.

    scen.py [-n N] [-v] [NAME...]      each scenario N times (the clock, so the random numbers, differing)

A scenario: (its start - a game START plays and the original freezes - , the words changed, the lines typed);
the start 'fresh' is a new game, the lines typed from the beginning.
"""
import argparse, math, os, random, struct, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sstorig, compare

g = {'SYMS': {}}
exec(open(os.path.join(HERE, 'syms.py')).read(), g)
SYMS = {v: k for k, v in g['SYMS'].items()}
EXT = {n: (a, sz, ds) for a, e, n, sz, ds in g['EXTENT']}
REALS = g['REALS']
IH = {'IHS': 0x2053, 'IHR': 0x2052, 'IHC': 0x2043, 'IHK': 0x204b, 'IHE': 0x2045, 'IHF': 0x2046, 'IHBLANK': 0x2020,
      'IHDOT': 0x202e, 'IHQUEST': 0x203f, 'IHP': 0x2050, 'IHSTAR': 0x202a, 'IHB': 0x2042, 'IHDOCKD': 0x4b44,
      'IHRED': 0x4452, 'IHGREEN': 0x5247, 'IHYELLO': 0x4c59}


def to_f(x):
    """a Python float as the REAL's bits (hi << 16 | lo), rounded"""
    if x == 0: return 0
    s = 1 if x < 0 else 0
    m, e = math.frexp(abs(x))           # x = m * 2**e, 0.5 <= m < 1
    mi = int(round(m * (1 << 24)))
    if mi >> 24: mi >>= 1; e += 1
    return (s << 31) | ((e + 128) << 23) | (mi & 0x7fffff)


def addr(name):
    """'ENERGY', 'KX(3)', 'GALAXY(2,5)', 'QUAD(4,7)' -> (address, is_real)"""
    if '(' in name:
        n, idx = name[:-1].split('(')
        idx = [int(v) for v in idx.split(',')]
        base, sz, ds = EXT[n]
        off = idx[0] - 1
        if len(idx) == 2: off += ds[0] * (idx[1] - 1)
        a = base + sz * off
        return a, sz == 4
    a = SYMS[name]
    return a, a in REALS


def patch(data, changes):
    w = list(struct.unpack('<%dH' % (len(data) // 2), data[:len(data) // 2 * 2]))
    for name, v in changes.items():
        a, real = addr(name)
        k = (a - 0o2412) // 2
        if isinstance(v, str): v = IH[v]
        if real:
            b = to_f(float(v))
            w[k], w[k + 1] = b >> 16, b & 0xffff
        else:
            w[k] = v & 0xffff
    return struct.pack('<%dH' % len(w), *w)


def word(data, name):
    a, real = addr(name)
    k = (a - 0o2412) // 2
    w = struct.unpack('<2H', data[2 * k:2 * k + 4])
    return (w[0] << 16 | w[1]) if real else (w[0] ^ 0x8000) - 0x8000


def f2py(f):
    if not (f >> 23) & 0xff: return 0.0
    m = (f & 0x7fffff | 0x800000) / float(1 << 24)
    return (-1 if f >> 31 else 1) * m * 2.0 ** (((f >> 23) & 0xff) - 128)


def date(data, dt):
    """DATE + dt, as a float for patch()"""
    return f2py(word(data, 'DATE')) + dt


def base_here(data, x, y):
    """a starbase in the quadrant, at sector x, y"""
    qx, qy, n = word(data, 'QUADX'), word(data, 'QUADY'), word(data, 'REMBASE')
    return {'QUAD(%d,%d)' % (x, y): 'IHB', 'BASEX': x, 'BASEY': y, 'REMBASE': n + 1, 'BASEQX(%d)' % (n + 1): qx,
            'BASEQY(%d)' % (n + 1): qy, 'GALAXY(%d,%d)' % (qx, qy): word(data, 'GALAXY(%d,%d)' % (qx, qy)) + 10}


def planet_here(data, x, y, cls=1, cry=1, known=0):
    qx, qy = word(data, 'QUADX'), word(data, 'QUADY')
    return {'QUAD(%d,%d)' % (x, y): 'IHP', 'PLANETX': x, 'PLANETY': y, 'IPLANET': 1, 'PLNETS(1,1)': qx,
            'PLNETS(1,2)': qy, 'PLNETS(1,3)': cls, 'PLNETS(1,4)': cry, 'PLNETS(1,5)': known,
            'NEWSTUF(%d,%d)' % (qx, qy): word(data, 'NEWSTUF(%d,%d)' % (qx, qy)) + 1}


def enemies(data, *es):
    """the quadrant's enemies replaced by es: (x, y, 'IHK'/'IHC'/'IHS'/'IHR', power)"""
    sx, sy, qx, qy = word(data, 'SECTX'), word(data, 'SECTY'), word(data, 'QUADX'), word(data, 'QUADY')
    ch = {}
    for i in range(1, 11):
        for j in range(1, 11):
            if word(data, 'QUAD(%d,%d)' % (i, j)) in (IH['IHK'], IH['IHC'], IH['IHS'], IH['IHR']):
                ch['QUAD(%d,%d)' % (i, j)] = 'IHDOT'
    nk = nc = 0
    for n, (x, y, t, p) in enumerate(es, 1):
        d = math.sqrt((x - sx) ** 2 + (y - sy) ** 2)
        ch.update({'QUAD(%d,%d)' % (x, y): t, 'KX(%d)' % n: x, 'KY(%d)' % n: y, 'KPOWER(%d)' % n: float(p),
                   'KDIST(%d)' % n: d, 'KAVGD(%d)' % n: d})
        nk += t != 'IHR'; nc += t == 'IHC'
    g = word(data, 'GALAXY(%d,%d)' % (qx, qy))
    ch.update({'NENHERE': len(es), 'KLHERE': nk, 'COMHERE': nc, 'ISHERE': int(any(e[2] == 'IHS' for e in es)),
               'IRHERE': sum(e[2] == 'IHR' for e in es), 'GALAXY(%d,%d)' % (qx, qy): g % 100 + 100 * nk})
    return ch


def freeze(lines, t=65536 * 7 + 1234):
    """the COMMON the original freezes after the lines (the last two: FREEZE, the name)"""
    scr = ['g %d' % t] + compare.keys(lines + ['FREEZE', 'F'])
    with tempfile.TemporaryDirectory() as d:
        m = sstorig.Machine(scr, files=d)
        try:
            for _ in range(400_000_000): m.step()
        except (sstorig.Stop, sstorig.R.Halt):
            pass
        return open(os.path.join(d, 'F.'), 'rb').read()


def both(data, lines, t):
    """the outputs of the original and of sst.sh thawing data (FROZEN, S) and typing lines"""
    scr = ['g %d' % t] + compare.keys(['FROZEN', 'S'] + lines)
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, 'S.'), 'wb').write(data)
        m = sstorig.Machine(scr, files=d)
        try:
            for _ in range(400_000_000): m.step()
        except (sstorig.Stop, sstorig.R.Halt):
            pass
        a = bytes(m.term.out)
    with tempfile.TemporaryDirectory() as d:
        open(os.path.join(d, 'S.TRK'), 'wb').write(data + bytes(2560 - len(data)))
        p = subprocess.run(['bash', compare.SH], input=('\n'.join(scr) + '\n').encode(), capture_output=True,
                           env=dict(os.environ, SST_TEST='1'), cwd=d, timeout=3000)
        if p.stderr: sys.stderr.write(p.stderr.decode('latin-1')[-2000:])
        b = p.stdout
    return a, b


def here(data):
    """the GALAXY word of the ship's quadrant"""
    return 'GALAXY(%d,%d)' % (word(data, 'QUADX'), word(data, 'QUADY'))


def dmp(name):
    """DEBUG's number for a word of the COMMON: the word at DATE + 2(N - 1)"""
    return '%d' % ((addr(name)[0] - 0o3326) // 2 + 1)


def ship_to(data, x, y):
    sx, sy = word(data, 'SECTX'), word(data, 'SECTY')
    return {'QUAD(%d,%d)' % (sx, sy): 'IHDOT', 'QUAD(%d,%d)' % (x, y): 'IHE', 'SECTX': x, 'SECTY': y}


def galaxy_only(data, keep):
    """every quadrant's Klingons and stars gone (its bases kept), but in the quadrants of keep {(x, y): word}"""
    ch = {}
    for i in range(1, 9):
        for j in range(1, 9):
            g = word(data, 'GALAXY(%d,%d)' % (i, j))
            ch['GALAXY(%d,%d)' % (i, j)] = keep.get((i, j), (g // 10 % 10) * 10)
    return ch


def active(data):
    """a game well along, the Klingons falling fast: the Super-commander goes for the bases"""
    return {'INDATE': date(data, -15), 'KILLK': 60}


def both_fresh(lines, t):
    """the outputs of the original and of sst.sh on a new game: the lines typed from the start"""
    scr = ['g %d' % t] + compare.keys(lines)
    return compare.run_orig(scr), compare.run_sh(scr)


START = {
    # a quadrant with enemies: tournament 1, short, expert; then moved next to them
    'fight': ['TOURNAMENT 1', 'SHORT', 'EXPERT', 'PW'],
    'long': ['TOURNAMENT 5', 'LONG', 'GOOD', 'PW'],
    'emer': ['TOURNAMENT 9', 'MEDIUM', 'EMERITUS', 'PW'],
}

# name: (start, changes, lines)
SCEN = {
    'win1': ('fight', lambda d: dict(enemies(d, (8, 7, 'IHK', 5)), REMKL=1, REMCOM=0, NSCREM=0, SKILL=1),
             ['SRSCAN', 'PHASERS 500', 'YES']),
    'win2': ('fight', lambda d: dict(enemies(d, (8, 7, 'IHK', 5)), REMKL=1, REMCOM=0, NSCREM=0, SKILL=2, DATE=3110.0),
             ['PHOTONS 1 8 7', 'NO']),
    'win4': ('fight', lambda d: dict(enemies(d, (8, 7, 'IHK', 5)), REMKL=1, REMCOM=0, NSCREM=0, SKILL=4),
             ['PHASERS 500', 'YES', 'NO']),
    'win5': ('emer', lambda d: dict(enemies(d, (2, 2, 'IHK', 5)), REMKL=1, REMCOM=0, NSCREM=0),
             ['PHASERS 500', 'NO', 'NO']),
    'win5c': ('emer', lambda d: dict(enemies(d, (2, 2, 'IHC', 5)), REMKL=1, REMCOM=1, NSCREM=0),
              ['PHASERS 900', 'YES', 'YES']),
    'ram': ('fight', lambda d: enemies(d, (10, 6, 'IHK', 300), (9, 8, 'IHR', 300)), ['MOVE 0 -2', 'SRSCAN', 'NO']),
    'fightc': ('fight', lambda d: dict(enemies(d, (3, 3, 'IHC', 900), (5, 9, 'IHK', 400), (7, 2, 'IHR', 400)),
                                       REMCOM=word(d, 'REMCOM') + 1),
               ['SHIELDS UP', 'PHASERS 600', 'PHOTONS 2 5 9 7 2', 'MOVE 1 1', 'PHASERS MANUAL 300 200 100',
                'SRSCAN', 'PHASERS AUTO 400', 'DAMAGES', 'NO']),
    'fights': ('long', lambda d: dict(enemies(d, (3, 3, 'IHS', 1200), (5, 9, 'IHK', 400)), ISCATE=1,
                                      ISX=word(d, 'QUADX'), ISY=word(d, 'QUADY')),
               ['SRSCAN', 'PHOTONS 1 3 3', 'PHASERS 800', 'MOVE 2 0', 'REST 1', 'SRSCAN', 'NO']),
    'timeout': ('fight', {'REMRES': 1.0}, ['REST 2', 'NO']),
    'timeout2': ('fight', {'REMRES': 1.0, 'REMKL': 1}, ['REST 2', 'NO']),
    'lifesup': ('fight', {'DAMAGE(5)': 5.0, 'LSUPRES': 0.5}, ['REST 1', 'NO']),
    'lifesup2': ('fight', {'DAMAGE(5)': 0.6, 'LSUPRES': 0.5}, ['REST 1', 'STATUS', 'REST 0.5', 'NO']),
    'energy': ('fight', {'ENERGY': 30.0}, ['MOVE 0 -3', 'NO']),
    'warp10': ('long', {'WARPFAC': 10.0, 'WFACSQ': 100.0, 'ENERGY': 9000.0, 'FUTURE(3)': 2000.01},
               ['REST 0.1', 'MOVE A 8 8 5 5', 'SRSCAN', 'MOVE A 1 1 5 5', 'STATUS', 'LRSCAN', 'MOVE A 4 4 4 4', 'CHART', 'NO']),
    'warp9': ('long', {'WARPFAC': 9.0, 'WFACSQ': 81.0, 'ENERGY': 9000.0},
              ['MOVE A 8 8 5 5', 'SRSCAN', 'MOVE A 1 1 5 5', 'STATUS', 'DAMAGES', 'NO']),
    'abandon0': ('fight', {'REMBASE': 0}, ['ABANDON', 'NO']),
    'abandon': ('fight', {}, ['ABANDON', 'SRSCAN', 'STATUS', 'DAMAGES', 'NO']),
    'help': ('fight', {}, ['HELP', 'SRSCAN', 'HELP', 'NO']),
    'helpfar': ('long', {'BASEQX(1)': 8, 'BASEQY(1)': 8, 'REMBASE': 1}, ['HELP', 'SRSCAN', 'NO']),
    'destruct': ('fight', {}, ['DESTRUCT', 'PW', 'NO']),
    'destructx': ('fight', {}, ['DESTRUCT', 'XX', 'SRSCAN', 'NO']),
    'report': ('fight', {'ICRYSTL': 1, 'CRYPROB': 0.4, 'FUTURE(5)': 3105.0, 'BATX': 2, 'BATY': 3, 'ISATB': 1,
                         'FUTURE(7)': 3106.5, 'CASUAL': 12, 'NHELP': 2}, ['REPORT', 'REQUEST', 'NO']),
    'report2': ('fight', {'ICRYSTL': 1, 'CRYPROB': 0.05}, ['REPORT', 'NO']),
    'eta': ('fight', {}, ['COMPUTER', '2 3', '0.5', '8', '3', 'NO', 'COMPUTER 3 4 5 6', 'NO', '9.5', '',
                          'COMPUTER 8 8', '3200', 'COMPUTER 1 1', '0', 'NO']),
    'crystals': ('fight', {'ICRYSTL': 1, 'ENERGY': 500.0, 'CRYPROB': 0.05}, ['CRYSTALS', 'YES', 'SRSCAN', 'NO']),
    'crystals2': ('fight', {'ICRYSTL': 1, 'ENERGY': 500.0, 'CRYPROB': 0.9}, ['CRYSTALS', 'YES', 'NO']),
    'deathray': ('fight', {}, ['DEATHRAY', 'YES', 'SRSCAN', 'NO']),
    'snova': ('fight', {'FUTURE(1)': 3100.05}, ['REST 0.2', 'SRSCAN', 'STATUS', 'NO']),
    'tractor': ('fight', {'FUTURE(2)': 3100.05}, ['REST 0.5', 'SRSCAN', 'NO']),
    'tractorsc': ('long', {'FUTURE(2)': 2100.05, 'ISCRAFT': 0, 'LANDED': 1}, ['REST 0.5', 'NO']),
    'tractorcraft': ('long', {'FUTURE(2)': 2100.05, 'ICRAFT': 1}, ['REST 0.5', 'NO']),
    'baseattack': ('long', {'FUTURE(4)': 2000.1}, ['REST 0.5', 'REPORT', 'REST 5', 'REPORT', 'NO']),
    'scmove': ('long', {'FUTURE(6)': 2000.1}, ['REST 0.5', 'REST 1', 'REST 2', 'REPORT', 'NO']),
    'snap': ('long', {'FUTURE(3)': 2000.1}, ['REST 0.5', 'REST 1', 'NO']),
    # a supernova in the quadrant (ATOVER after a command that took time)
    'atover': ('fight', lambda d: {'GALAXY(%d,%d)' % (word(d, 'QUADX'), word(d, 'QUADY')): 1000}, ['REST 0.1', 'SRSCAN', 'NO']),
    'atoverland': ('fight', lambda d: dict(planet_here(d, 9, 9), **{'GALAXY(%d,%d)' % (word(d, 'QUADX'), word(d, 'QUADY')): 1000,
                                           'LANDED': 1, 'IMINE': 1, 'INORBIT': 1}), ['REST 0.1', 'SRSCAN', 'NO']),
    'atoverland2': ('fight', lambda d: dict(planet_here(d, 9, 9), **{'GALAXY(%d,%d)' % (word(d, 'QUADX'), word(d, 'QUADY')): 1000,
                                            'LANDED': 1, 'SHLDUP': 1}), ['REST 0.1', 'NO']),
    'atoverland3': ('fight', lambda d: dict(planet_here(d, 9, 9), **{'GALAXY(%d,%d)' % (word(d, 'QUADX'), word(d, 'QUADY')): 1000,
                                            'LANDED': 1, 'DAMAGE(12)': 2.0}), ['REST 0.1', 'NO']),
    'atovercraft': ('fight', lambda d: {'GALAXY(%d,%d)' % (word(d, 'QUADX'), word(d, 'QUADY')): 1000, 'ICRAFT': 1},
                    ['REST 0.1', 'NO']),
    'atoverwarp': ('fight', lambda d: {'GALAXY(%d,%d)' % (word(d, 'QUADX'), word(d, 'QUADY')): 1000, 'DAMAGE(6)': 3.0},
                   ['REST 0.1', 'NO']),
    # endings
    'martyr': ('fight', lambda d: dict(enemies(d, (9, 7, 'IHK', 100)), REMKL=1, REMCOM=0, NSCREM=0), ['DESTRUCT', 'PW', 'NO']),
    'treaty': ('fight', lambda d: dict(enemies(d), REMKL=1, REMCOM=0, NSCREM=0, REMRES=9000.0), ['DESTRUCT', 'PW', 'NO']),
    'treaty2': ('long', lambda d: dict(REMKL=3, REMCOM=1, REMRES=3000.0), ['DESTRUCT', 'PW', 'NO']),
    'win2b': ('fight', lambda d: dict(enemies(d, (8, 7, 'IHK', 5)), REMKL=1, REMCOM=0, NSCREM=0, SKILL=2),
              ['PHASERS 500', 'NO', 'NO']),
    'win3': ('fight', lambda d: dict(enemies(d, (8, 7, 'IHK', 5)), REMKL=1, REMCOM=0, NSCREM=0, SKILL=3,
                                     STARKL=4, NHELP=1, CASUAL=30, BASEKL=1, NPLANKL=1), ['PHASERS 500', 'NO', 'NO']),
    'winfq': ('fight', lambda d: dict(enemies(d, (8, 7, 'IHK', 5)), REMKL=1, REMCOM=0, NSCREM=0, SHIP='IHF', SKILL=2),
              ['PHASERS 500', 'NO', 'NO']),
    'win0': ('fight', lambda d: dict(enemies(d, (8, 7, 'IHK', 5)), REMKL=1, REMCOM=0, NSCREM=0, SHIP=0, SKILL=3),
             ['PHASERS 500', 'NO', 'NO']),
    'cannibals': ('fight', lambda d: dict(planet_here(d, 9, 9), LANDED=1, INORBIT=1, ISCRAFT=1), ['ABANDON', 'NO']),
    # phasers asked for their way
    'phasask': ('fight', lambda d: enemies(d, (3, 3, 'IHK', 300), (5, 9, 'IHK', 300)),
                ['PHASERS', 'M', '100 200', 'PHASERS', 'AUTOMATIC', '400', 'PHASERS', 'X', 'AUTO', '300 NO',
                 'PHASERS MANUAL', '50 60', 'PHASERS AUTOMATIC NO', '300', 'SHIELDS UP', 'PHASERS 200 NO', 'NO']),
    'phasdam': ('fight', lambda d: dict(enemies(d, (3, 3, 'IHK', 300)), **{'DAMAGE(3)': 2.0}), ['PHASERS 300', 'NO']),
    'phasshc': ('fight', lambda d: dict(enemies(d, (3, 3, 'IHK', 300)), **{'DAMAGE(13)': 2.0, 'SHLDUP': 1}),
                ['PHASERS 300', 'PHASERS 300', 'NO']),
    # planets with damages
    'planetdam': ('fight', lambda d: dict(planet_here(d, 9, 9, 3, 1, 1), **{'DAMAGE(6)': 2.0, 'DAMAGE(7)': 2.0,
                                                                          'DAMAGE(12)': 1.0, 'DAMAGE(10)': 1.0}),
                  ['ORBIT', 'TRANSPORT', 'SHUTTLE', 'NO']),
    'planetmac': ('fight', lambda d: dict(planet_here(d, 9, 9, 3, 1, 1), **{'DAMAGE(10)': -10.0, 'INORBIT': 1}),
                  ['SHUTTLE', 'TRANSPORT', 'YES', 'SHUTTLE', 'NO']),
    'planetfq': ('fight', lambda d: dict(planet_here(d, 9, 9, 3, 1, 1), **{'DAMAGE(10)': -1.0, 'INORBIT': 1, 'SHIP': 'IHF'}),
                 ['SHUTTLE', 'DEATHRAY', 'NO']),
    'planettime': ('fight', lambda d: dict(planet_here(d, 9, 9, 3, 1, 1), **{'REMRES': 0.5, 'INORBIT': 1, 'HEIGHT': 5000.0}),
                   ['SHUTTLE', 'NO', 'SHUTTLE', 'YES', 'NO']),
    'rescue': ('fight', lambda d: dict(planet_here(d, 9, 9, 3, 1, 1), **{'INORBIT': 1, 'LANDED': 1, 'ISCRAFT': 1,
                                                                       'DAMAGE(12)': 1.0}), ['SHUTTLE', 'SHUTTLE', 'NO']),
    'tractorsc2': ('long', lambda d: {'FUTURE(2)': date(d, 0.05), 'ISCRAFT': 0},
                   ['REST 0.5', 'YES', 'SRSCAN', 'NO']),
    'tractorcraft2': ('long', lambda d: {'FUTURE(2)': date(d, 0.05), 'ICRAFT': 1}, ['REST 0.5', 'YES', 'NO']),
    'cancelrest': ('long', lambda d: {'FUTURE(4)': date(d, 0.1)}, ['REST 3', 'YES', 'YES', 'REPORT', 'NO']),
    'cancelrest2': ('long', lambda d: {'INDATE': date(d, -6), 'KILLK': 40, 'FUTURE(6)': date(d, 0.05)},
                    ['REST 5', 'YES', 'YES', 'REPORT', 'REST 5', 'YES', 'NO', 'NO']),
    'novaplanet': ('fight', lambda d: dict(planet_here(d, 6, 8), **{'QUAD(5,8)': 'IHSTAR'}), ['PHOTONS 1 5 8', 'SRSCAN', 'NO']),
    'novahole': ('fight', lambda d: dict(enemies(d, (6, 3, 'IHK', 300)), **{'QUAD(6,4)': 'IHSTAR', 'QUAD(6,2)': 'IHBLANK'}),
                 ['PHOTONS 1 6 4', 'SRSCAN', 'NO']),
    'helpfail': ('long', lambda d: {'BASEQX(1)': 8, 'BASEQY(1)': 8, 'REMBASE': 1}, ['HELP', 'SRSCAN', 'HELP', 'HELP', 'NO']),
    'abandonfq': ('fight', {'SHIP': 'IHF'}, ['ABANDON', 'NO']),
    'abandoncr': ('fight', {'DAMAGE(10)': 2.0}, ['ABANDON', 'NO']),
    'abandonmac': ('fight', {'DAMAGE(10)': -10.0}, ['ABANDON', 'NO']),
    'abandonland': ('fight', {'LANDED': 1}, ['ABANDON', 'NO']),
    'abandoncraft': ('fight', {'ISCRAFT': 0}, ['ABANDON', 'NO']),

    'torpbase': ('fight', lambda d: base_here(d, 3, 3), ['PHOTONS 1 3 3', 'SRSCAN', 'REPORT', 'NO']),
    'torpplanet': ('fight', lambda d: planet_here(d, 4, 4), ['SENSORS', 'PHOTONS 1 4 4', 'SRSCAN', 'PLANETS', 'NO']),
    'torpthing': ('fight', {'QUAD(5,5)': 'IHQUEST'}, ['PHOTONS 1 5 5', 'SRSCAN', 'NO']),
    'torphole': ('fight', {}, ['PHOTONS 1 6 1', 'MOVE A 6 1', 'NO']),
    'basekill': ('fight', lambda d: dict(base_here(d, 3, 3), **{'CX(1)': 6, 'CY(1)': 2, 'BATX': 6, 'BATY': 2,
                                                                 'FUTURE(5)': date(d, 0.05)}),
                 ['REST 0.3', 'SRSCAN', 'REPORT', 'NO']),
    'planetwork': ('fight', lambda d: dict(planet_here(d, 9, 9, 2, 1, 0)),
                   ['SENSORS', 'ORBIT', 'TRANSPORT', 'YES', 'MINE', 'TRANSPORT', 'CRYSTALS', 'YES', 'ORBIT',
                    'SHUTTLE', 'YES', 'SHUTTLE', 'MINE', 'SHUTTLE', 'REPORT', 'PLANETS', 'NO']),
    'scattack': ('long', lambda d: {'INDATE': date(d, -6), 'KILLK': 40, 'FUTURE(6)': date(d, 0.05)},
                 ['REST 1', 'YES', 'REST 2', 'YES', 'REPORT', 'REST 3', 'YES', 'REPORT', 'REST 3', 'YES', 'REPORT',
                  'NO', 'NO']),

    # aimed at the statements no game and no case above had run (cover.py), with the help of the RSX-11 source
    'blank': ('fight', {}, ['  ', 'SRSCAN', 'NO']),
    'cramf': ('fight', {'KPOWER(20)': -12.5, 'KDIST(20)': 40000.0, 'KAVGD(20)': -40000.0},
              ['DEBUG', 'REAL', dmp('KPOWER(20)'), 'DEBUG', 'REAL', dmp('KDIST(20)'), 'DEBUG', 'REAL',
               dmp('KAVGD(20)'), 'DEBUG', 'INTEGER', dmp('REMKL'), 'NO']),
    'debug': ('long', lambda d: dict(enemies(d, (3, 3, 'IHC', 900), (5, 9, 'IHK', 400)), IDEBUG=1,
                                     REMCOM=word(d, 'REMCOM') + 1, **{'FUTURE(6)': date(d, 0.05)}),
              ['REST 0.5', 'YES', 'MOVE 0 0.1', 'PHASERS 300', 'REST 1', 'YES', 'NO']),
    'freshdebug': ('fresh', None, ['TOURNAMENT', '5', 'SHORT', 'NOVICE', 'DEBUG', 'SRSCAN', 'REST 1', 'YES',
                                   'MOVE 1 0', 'LRSCAN', 'MOVE 0 1', 'NO']),
    'ramsc': ('fight', lambda d: dict(enemies(d, (10, 7, 'IHS', 300)), ISX=word(d, 'QUADX'), ISY=word(d, 'QUADY'),
                                      NSCREM=1), ['MOVE -0.2 0', 'SRSCAN', 'NO']),
    'ramlast': ('fight', lambda d: dict(enemies(d, (10, 6, 'IHK', 300)), REMKL=1, REMCOM=0, NSCREM=0),
                ['MOVE -0.3 0', 'NO', 'NO']),
    'tractor0': ('fight', lambda d: {'FUTURE(2)': date(d, 0.05), 'REMCOM': 0}, ['REST 0.5', 'REPORT', 'NO']),
    'baseatk': ('long', lambda d: dict(enemies(d), ISATB=1, **{'CX(1)': 5, 'CY(1)': 6, 'FUTURE(4)': date(d, 0.05),
                                                              'FUTURE(7)': date(d, 3.0)}),
                ['REST 0.5', 'REPORT', 'NO']),
    'scatknobase': ('long', lambda d: dict(enemies(d), ISATB=2, ISX=3, ISY=2, **{'FUTURE(7)': date(d, 0.05)}),
                    ['REST 0.5', 'REPORT', 'NO']),
    'basekillsn': ('fight', lambda d: dict(base_here(d, 3, 3), **{'CX(1)': 6, 'CY(1)': 2, 'BATX': 6, 'BATY': 2,
                                                                   'FUTURE(5)': date(d, 0.05), 'STARCH(6,2)': 1005}),
                   ['REST 0.3', 'CHART', 'NO']),
    'scnobase': ('long', lambda d: dict(enemies(d), REMBASE=0, **{'FUTURE(6)': date(d, 0.05)}), ['REST 0.5', 'NO']),
    'scatbase': ('long', lambda d: dict(enemies(d), **active(d), ISX=5, ISY=5, BATX=8, BATY=2,
                                        **{'FUTURE(6)': date(d, 0.05), 'FUTURE(5)': date(d, 2.0)}),
                 ['REST 0.5', 'REPORT', 'NO']),
    'scatbaseradio': ('long', lambda d: dict(enemies(d), **active(d), ISX=5, ISY=5, BATX=8, BATY=2,
                                             **{'FUTURE(6)': date(d, 0.05), 'FUTURE(5)': date(d, 2.0), 'DAMAGE(9)': 1.0}),
                      ['REST 0.5', 'NO']),
    'scnotarget': ('long', lambda d: dict(enemies(d), **active(d), REMBASE=1, **{'BASEQX(1)': 3, 'BASEQY(1)': 8,
                                                                                 'FUTURE(6)': date(d, 0.05)}),
                   ['REST 0.5', 'NO']),
    'sccombase': ('long', lambda d: dict(enemies(d), **active(d), REMBASE=1, **{'BASEQX(1)': 7, 'BASEQY(1)': 5,
                                                                                'CX(1)': 7, 'CY(1)': 5,
                                                                                'FUTURE(6)': date(d, 0.05)}),
                  ['REST 0.5', 'NO']),
    'scthrough': ('long', lambda d: dict(enemies(d), **active(d), ISX=2, ISY=8, REMBASE=1,
                                         **{'BASEQX(1)': 4, 'BASEQY(1)': 8, 'FUTURE(6)': date(d, 0.05)}),
                  ['REST 0.5', 'NO']),
    'movcomdock': ('fight', lambda d: dict(base_here(d, 9, 8), **enemies(d, (3, 3, 'IHC', 900)), CONDIT='IHDOCKD',
                                           REMCOM=word(d, 'REMCOM') + 1), ['REST 0.5', 'YES', 'NO']),
    'novaplanet2': ('fight', lambda d: dict(planet_here(d, 6, 8), **{'QUAD(7,8)': 'IHSTAR'}),
                    ['PHOTONS 1 7 8', 'SRSCAN', 'PLANETS', 'NO']),
    'novaplanetland': ('fight', lambda d: dict(planet_here(d, 6, 8), LANDED=1, **{'QUAD(7,8)': 'IHSTAR'}),
                       ['PHOTONS 1 7 8', 'NO']),
    'novahole2': ('fight', lambda d: dict(enemies(d, (6, 3, 'IHC', 900)), REMCOM=word(d, 'REMCOM') + 1,
                                          **{'QUAD(6,4)': 'IHSTAR', 'QUAD(6,2)': 'IHBLANK'}),
                  ['PHOTONS 1 6 4', 'SRSCAN', 'NO']),
    'novaring': ('fight', lambda d: dict(ship_to(d, 5, 5), SHLDUP=1, SHIELD=9000.0,
                                         **{'QUAD(4,5)': 'IHSTAR', 'QUAD(5,6)': 'IHSTAR', 'QUAD(6,5)': 'IHSTAR',
                                            'QUAD(5,4)': 'IHSTAR'}),
                 ['PHOTONS 1 4 5', 'SRSCAN', 'NO']),
    'snovalucky': ('fight', lambda d: dict(galaxy_only(d, {(2, 7): 201}), REMKL=2, REMCOM=0, NSCREM=0, INSTAR=1,
                                           **{'FUTURE(1)': date(d, 0.05)}), ['REST 0.2', 'NO', 'NO']),
    'snovahere': ('fight', lambda d: dict(galaxy_only(d, {(word(d, 'QUADX'), word(d, 'QUADY')): word(d, here(d))}),
                                          JUSTIN=0, INSTAR=word(d, here(d)) % 10, **{'FUTURE(1)': date(d, 0.05)}),
                  ['REST 0.2', 'NO', 'NO']),
    'helpnobase': ('fight', {'REMBASE': 0}, ['HELP', 'NO']),
    'helpland': ('fight', {'LANDED': 1}, ['HELP', 'NO']),
    'helpcraft': ('fight', {'ISCRAFT': 0}, ['HELP', 'NO']),
    'shields': ('fight', {'SHLDUP': 1}, ['SHIELDS', 'NO', 'YES', 'SHIELDS FOO', 'NO', 'NO', 'SHIELDS', 'YES', 'NO']),
    'srsupport': ('fight', {'DAMAGE(5)': 2.0, 'CONDIT': 'IHDOCKD'}, ['SRSCAN', 'STATUS', 'NO']),
    'srchart': ('fight', {}, ['SRSCAN CHART', 'NO', 'SRSCAN NO', 'SRSCAN YES CHART', 'NO']),
    'atoverwin': ('fight', lambda d: {here(d): 1000, 'REMKL': 0}, ['REST 0.1', 'NO', 'NO']),
    'destructcomp': ('fight', {'DAMAGE(11)': 2.0}, ['DESTRUCT', 'NO']),
    'chartsn': ('fight', {'STARCH(1,1)': 1005, 'STARCH(2,3)': 1012}, ['CHART', 'NO']),
    'dockorbit': ('fight', {'INORBIT': 1}, ['DOCK', 'NO']),
    'getcd': ('fight', {}, ['MOVE A', '5 5', 'MOVE A', 'X', 'MOVE A', '', '6 3 5 5', 'NO']),
    'setwarp': ('fight', {}, ['WARP', '5', 'WARP X', 'WARP 0.5', 'WARP 11', 'WARP', '', '7', 'NO']),
    'etadate': ('fight', {}, ['COMPUTER 3 3', '3105', 'NO', 'NO']),
    'phasno': ('fight', lambda d: enemies(d, (3, 3, 'IHK', 300), (5, 9, 'IHK', 300)),
               ['PHASERS NO AUTO 300', 'PHASERS MANUAL 100 200 NO', 'PHASERS 0', 'NO']),
    'phasup': ('fight', lambda d: dict(enemies(d, (3, 3, 'IHK', 300)), SHLDUP=1), ['PHASERS 0', 'PHASERS -5', 'NO']),
    'phasman': ('fight', lambda d: dict(enemies(d, (3, 3, 'IHK', 300), (5, 9, 'IHK', 300)), SHLDUP=1),
                ['PHASERS MANUAL 100 200 NO', 'NO']),
    'phassmall': ('fight', lambda d: enemies(d, (1, 1, 'IHK', 300)), ['PHASERS MANUAL 0.004', 'NO']),
    'attackshield': ('fight', lambda d: dict(enemies(d, (3, 3, 'IHK', 600), (5, 9, 'IHK', 600), (2, 2, 'IHC', 1200)),
                                             SHLDUP=1, SHIELD=3.0, REMCOM=word(d, 'REMCOM') + 1),
                     ['REST 0.2', 'YES', 'REST 0.2', 'YES', 'NO']),
    'photons4': ('fight', lambda d: enemies(d, (3, 3, 'IHK', 300), (5, 9, 'IHK', 300)), ['PHOTONS 4', '2', '3 3', '5 9', 'NO']),
    'photonscopy': ('fight', lambda d: enemies(d, (3, 3, 'IHK', 300), (5, 9, 'IHK', 300)), ['PHOTONS 3 3 3', 'NO']),
    'photonsask': ('fight', lambda d: enemies(d, (3, 3, 'IHK', 300), (5, 9, 'IHK', 300)), ['PHOTONS 2', '3 3', '5 9', 'NO']),
    'torpplanetland': ('fight', lambda d: dict(planet_here(d, 4, 4), LANDED=1), ['PHOTONS 1 4 4', 'NO']),
    'torpbasesn': ('fight', lambda d: dict(base_here(d, 3, 3), **{'STARCH(6,2)': -1}), ['PHOTONS 1 3 3', 'NO']),
    'thing': ('fight', lambda d: {'THINGX': word(d, 'QUADX'), 'THINGY': word(d, 'QUADY') + 1}, ['MOVE 1 0', 'SRSCAN', 'NO']),
    'thingdam': ('fight', lambda d: {'THINGX': word(d, 'QUADX'), 'THINGY': word(d, 'QUADY') + 1, 'DAMAGE(1)': 1.0},
                 ['MOVE 1 0', 'NO']),
    'noplanet': ('fight', lambda d: {'NEWSTUF(%d,%d)' % (word(d, 'QUADX'), word(d, 'QUADY') + 1): 1}, ['MOVE 1 0', 'NO']),
    'orbitwarp': ('fight', lambda d: dict(planet_here(d, 9, 9, 3, 1, 1), **{'DAMAGE(6)': 2.0}), ['ORBIT', 'NO']),
    'shuttletime': ('fight', lambda d: dict(planet_here(d, 9, 9, 3, 1, 1), INORBIT=1, REMTIME=0.001, HEIGHT=5000.0),
                    ['SHUTTLE', 'NO', 'NO']),
    'transdam': ('fight', lambda d: dict(planet_here(d, 9, 9, 3, 1, 1), INORBIT=1, **{'DAMAGE(12)': 1.0}),
                 ['TRANSPORT', 'NO']),
}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('-n', type=int, default=3)
    ap.add_argument('-v', action='store_true')
    ap.add_argument('names', nargs='*')
    a = ap.parse_args()
    starts = {}
    nd = 0
    for name in a.names or SCEN:
        st, ch, lines = SCEN[name]
        if st != 'fresh':
            if st not in starts: starts[st] = freeze(START[st])
            data = patch(starts[st], ch(starts[st]) if callable(ch) else ch)
        for k in range(a.n):
            t = 65536 * 7 + 1234 + 977 * k
            o, s = both_fresh(lines, t) if st == 'fresh' else both(data, lines, t)
            d = compare.first_diff(o, s)
            if d < 0:
                print('%s/%d same (%d bytes)' % (name, k, len(o)))
                if a.v: print(compare.show(o))
            else:
                nd += 1
                print('%s/%d DIFFERS at %d' % (name, k, d))
                lo = max(0, d - 600)
                print('--- original:'); print(compare.show(o[lo:d + 300]))
                print('--- sst.sh:'); print(compare.show(s[lo:d + 300]))
    print('%d differ' % nd)


if __name__ == '__main__':
    main()
