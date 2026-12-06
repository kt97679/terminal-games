#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Kirill Timofeev
"""compare.py - the original ADVENT.SAV (adventorig.py, in rt11play's PDP-11) and advent.sh's test mode
(ADVENT_TEST=1) on the same scripts: their output, byte for byte (the echo of the lines typed in it), and the
saved game's file each leaves.

    compare.py --bot N [--seed S] [--lines L]   N games of a player that reads the original's memory: it walks
                                                the travel table, takes what it finds, lights the lamp, saves and
                                                restores, and types wrong words, wrong lines and nonsense too
    compare.py --state N [--seed S] [--lines L] N games restored from saved games made up with asave.py (the
                                                player anywhere, treasures home or carried, objects about,
                                                dwarves near, the cave closing, closed or all but won, hints
                                                due, the last life), then the player
    compare.py --play [-d "M D Y"] LINE...      the lines typed (Cyrillic or KOI-7's Latin), shown as the
                                                terminal had them
    compare.py --script FILE [-v]               one script
"""
import argparse, os, random, re, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import adventorig, asave

SH = os.path.join(HERE, '..', 'advent.sh')
KOI = 'ЮАБЦДЕФГХИЙКЛМНОПЯРСТУЖВЬЫЗШЭЩЧ'
SMALL = 'юабцдефгхийклмнопярстужвьызшэщчъ'


def keys(line):
    """a line as the KOI-7 keyboard typed it: Cyrillic letters 0140-0176, the rest as it is; Return"""
    out = []
    for ch in line:
        u = ch.upper().replace('Ё', 'Е')
        out.append(0o140 + KOI.index(u) if u in KOI else ord(ch))
    return ['k %d' % k for k in out] + ['k 13']


def show(b):
    """the output as the terminal showed it (SO: the Russian set)"""
    so, s = 0, []
    for c in b:
        if c == 14 or c == 15:
            so = c == 14
        elif c == 13:
            continue
        elif 0o140 <= c < 0o177:
            s.append(KOI[c - 0o140])
        elif so and 0o100 <= c < 0o140:
            s.append(SMALL[c - 0o100])
        else:
            s.append(chr(c))
    return ''.join(s)


OPENING = ['войди', 'возьми ключи', 'возьми лампу', 'выйди', 'юг', 'юг', 'юг', 'открой решетку', 'вниз',
           'включи лампу']                     # (into the cave)


class Bot:
    """at every line the program reads: a motion its location's travel table has, or a take, a drop, the lamp,
    the inventory, the score, a save, a restore after one, a word at random, a line of junk"""
    def __init__(self, rng, lines):
        self.rng, self.q, self.n, self.lines, self.saved, self.seen = rng, [], 0, lines, False, set()
        self.opening = OPENING[:rng.choice([0, 4, 10, 10, 10, 10])]
        self.words = None

    def vocabulary(self, m):
        w = lambda a: m.rw(a)
        self.words = {}
        for i in range(1, 301):
            k = w(0o34014 + 2 * i)
            if k == 0o177777:
                break
            t = ''
            for v in (w(0o35144 + 2 * i), w(0o36274 + 2 * i)):
                for b in (v & 255, v >> 8):
                    t += KOI[b - 0o140] if 0o140 <= b < 0o177 else chr(b)
            self.words.setdefault(k, []).append(t.rstrip())

    def word(self, k):
        return self.rng.choice(self.words[k]) if k in self.words else None

    def __call__(self, m):
        if not self.q:
            self.n += 1
            if self.n > self.lines:
                return None
            self.q = [int(x[2:]) for x in keys(self.line(m))]
        return self.q.pop(0)

    def line(self, m):
        if self.words is None:
            self.vocabulary(m)
        if self.opening:
            return self.opening.pop(0)
        rng = self.rng
        s = lambda a: (lambda v: v - 65536 if v > 32767 else v)(m.rw(a))
        loc = s(0o42542)
        self.seen.add(loc)
        tail = show(bytes(m.term.out[-160:]).replace(b'\r', b''))
        if tail.endswith('?\n>') or tail.endswith('? \n>'):
            if 'ЗАКОНЧИТЬ' in tail or 'УЙТИ' in tail:
                return rng.choice(['нет'] * 30 + ['да', 'н', 'NO', 'abc'])
            if 'ВОСКРЕС' in tail or 'ПОПРОБ' in tail:
                return rng.choice(['да'] * 12 + ['нет', 'д', 'YES', 'abc'])
            if rng.random() < 0.9:
                return rng.choice(['да', 'да', 'нет', 'д', 'н', 'YES', 'NO', 'Y', 'N', 'ДА', 'нет ', 'дак'])
        r = rng.random()
        objs, o = [], s(0o37426 + 2 * loc) if 0 < loc <= 150 else 0
        while 0 < o and len(objs) < 20:
            objs.append(o if o <= 100 else o - 100)
            o = s(0o40102 + 2 * o)
        held = [o for o in range(1, 101) if s(0o40722 + 2 * o) == -1]
        if r < 0.5 and 0 < loc <= 150:
            kk, moves, new = s(0o42644 + 2 * loc), [], []
            while 0 < kk <= 750:
                v, d = s(0o47276 + 2 * kk), s(0o55166 + 2 * kk)
                if abs(v) in self.words and abs(v) != 1:
                    moves.append(abs(v))
                    if 0 < d <= 300 and d not in self.seen:
                        new.append(abs(v))
                if v < 0:
                    break
                kk += 1
            if new and rng.random() < 0.6:
                moves = new
            if moves:
                return self.word(rng.choice(moves)) + ('' if rng.random() < 0.9 else ' ' + self.word(1001))
        if r < 0.62 and objs:
            o = rng.choice(objs)
            if 1000 + o in self.words:
                return rng.choice(['возьми ', 'бери ', 'взять ', 'возь ']) + self.word(1000 + o)
        if r < 0.66 and held:
            o = rng.choice(held)
            if 1000 + o in self.words:
                return rng.choice(['брось ', 'брос ', 'кинь ', 'пои ']) + self.word(1000 + o)
        if r < 0.7 and 2 in held and s(0o45166 + 2) == 0:
            return rng.choice(['включи лампу', 'вклю ламп', 'свет', 'зажги'])
        if r < 0.73:
            return rng.choice(['имущество', 'имущ', 'эффект', 'осмотрись', 'смотри', 'кратко', 'читай', 'часы',
                               'помоги', 'справка', 'ИНВЕ'])
        if r < 0.745:
            self.saved = True
            return rng.choice(['сохрани', 'запиши', 'пауза'])
        if r < 0.755 and self.saved:
            return rng.choice(['восстанови', 'вспомни'])
        if r < 0.9:
            ks = list(self.words)
            a, b = self.word(rng.choice(ks)), self.word(rng.choice(ks))
            return rng.choice([a, a + ' ' + b, b + ' ' + a, ' ' + a, a + '  ' + b, a.lower()])
        return rng.choice(['', '   ', 'xyzzy', 'plugh', 'wojdi', 'WOJDI', 'ПЛЮХ', 'ЕНТЕР', 'ENTER STREAM',
                           'ENTER WATER', 'WEST', 'WEST', 'войди дом', 'aa\x7f\x7fвосток', 'abc\x15юг',
                           'очень длинная строка из многих слов которую никто не поймет', 'с\x7f', '1 2 3',
                           'скажи ' + self.word(rng.choice(list(self.words))), 'скажи', 'кря', 'фу', 'фум',
                           'кре', 'пекс', 'фекс', 'ВЫВЕЗ', 'на\x15', 'вниз вверх'])


BASE = None


def base_save():
    """a saved game of the start (the building), the original's"""
    global BASE
    if BASE is None:
        BASE = adventorig.run(['d 1 1 94'] + keys('нет') + keys('войди') + keys('сохрани'), full=True)[1]
    return BASE


def state(rng):
    """a saved game made up: the player somewhere, the treasures here and there, the dwarves about, the cave about
    to close or closed, the hints near, objects to try things on - for the scripts that restore it"""
    st = asave.State(base_save())
    v = st.v
    locs = [l for l in range(1, 141) if v['KEY'][l] and v['LTEXT'][l]]
    loc = rng.choice(locs + [3] * 10 + list(range(15, 40)) + [115, 116] * 5)
    v['OLDLOC'] = rng.choice(locs)
    v['LOC'] = v['NEWLOC'] = loc
    trs = [o for o in range(50, v['MAXTRS'] + 1) if v['PTEXT'][o]]
    for o in trs:
        r = rng.random()
        if r < 0.3:
            st.move(o, 3)
            v['PROP'][o] = 0
        elif r < 0.45 and o not in (55, 64):
            st.take(o)
            v['PROP'][o] = 0
        elif r < 0.55:
            v['PROP'][o] = 0
    v['TALLY'] = sum(1 for o in trs if v['PROP'][o] < 0)
    # objects to try things on (not the knife: it has no texts - the original would read past ATEXT.DAT's end)
    things = [1, 2, 4, 5, 6, 8, 10, 11, 14, 15, 16, 19, 20, 24, 28, 35, 39, 58, 64, 50, 56, 57]
    for o in rng.sample(things, rng.randint(0, 6)):
        if rng.random() < 0.5:
            st.move(o, loc)
        elif o not in (11, 24, 35, 64):
            st.take(o)
    if rng.random() < 0.6:
        if v['PLACE'][2] != -1:
            st.take(2)
        v['PROP'][2] = 1
    if rng.random() < 0.5:
        v['DFLAG'] = rng.choice([2, 2, 3, 4])
        for i in range(1, 7):
            if rng.random() < 0.6:
                v['DLOC'][i] = rng.choice([loc, loc, rng.randint(15, 140)])
                v['ODLOC'][i] = v['DLOC'][i]
        if rng.random() < 0.3:
            v['PROP'][55] = -1
    r = rng.random()
    if r < 0.15:
        v['TALLY'], v['CLOCK1'] = 0, rng.randint(1, 4)
    elif r < 0.25:
        v['TALLY'], v['CLOCK1'], v['CLOSNG'], v['CLOCK2'] = 0, -1, -1, rng.randint(1, 4)
    elif r < 0.35:
        v['TALLY'], v['CLOCK1'], v['CLOSNG'], v['CLOSED'], v['CLOCK2'] = 0, -1, -1, -1, 999
        v['LOC'] = v['NEWLOC'] = rng.choice([115, 116])
        for o, l in ((6, 116), (20, 115), (2, 115), (5, 115)):
            st.move(o, l)
    for h in range(4, 10):
        if rng.random() < 0.3:
            v['HINTLC'][h] = v['HINTS'][h] - rng.randint(1, 3)
    v['NUMDIE'] = rng.choice([0, 0, 1, 2])
    if rng.random() < 0.2:
        v['ABBNUM'], v['DETAIL'] = 10000, 3
    v['TURNS'] = rng.randint(0, 500)
    if rng.random() < 0.25:                       # the end near: all or most treasures home, the cave closed
        for o in trs:
            if rng.random() < 0.9:
                st.move(o, 3)
                v['PROP'][o] = 0
        v['TALLY'], v['CLOCK1'], v['CLOSNG'], v['CLOSED'], v['CLOCK2'] = 0, -1, -1, -1, 999
        v['DFLAG'], v['NUMDIE'] = max(v['DFLAG'], 1), rng.choice([0, 0, 1])
        v['LOC'] = v['NEWLOC'] = rng.choice([115, 116])
        st.move(6, rng.choice([115, 116]))
        v['PROP'][6] = 0
        if rng.random() < 0.5:
            st.move(16, 108)
    return st.bytes()


def run_sh(script, save):
    env = dict(os.environ, ADVENT_TEST='1', ADVENT_SAVE=save)
    p = subprocess.run(['bash', SH], input=('\n'.join(script) + '\n').encode(), capture_output=True, env=env,
                       timeout=3600)
    data = open(save, 'rb').read() if os.path.exists(save) else None
    return p.stdout, p.stderr.decode(), data


def one(script, verbose=False, player=None):
    out, sav, played = adventorig.run(script, full=True, player=player)
    if played:
        script = script + played
    d = tempfile.mkdtemp(prefix='advent-cmp-')
    sh, err, sav2 = run_sh(script, os.path.join(d, 'ASAVE.DAT'))
    same = out == sh and sav == sav2
    if not same and verbose:
        if out != sh:
            i = next((k for k in range(min(len(out), len(sh))) if out[k] != sh[k]), min(len(out), len(sh)))
            print('first difference at byte %d (line %d):' % (i, out[:i].count(10)))
            print('--- original:\n' + show(out[max(0, i - 400):i + 200]))
            print('--- advent.sh:\n' + show(sh[max(0, i - 400):i + 200]))
        else:
            print('the saved games differ:', None if sav is None else len(sav), None if sav2 is None else len(sav2))
    if err:
        print(err[-2000:])
    return same, out, script


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--bot', type=int)
    ap.add_argument('--state', type=int)
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--lines', type=int, default=400)
    ap.add_argument('--script')
    ap.add_argument('--play', nargs='*')
    ap.add_argument('-d', default='12 6 126')
    ap.add_argument('-v', action='store_true')
    a = ap.parse_args()
    if a.script or a.play is not None:
        script = open(a.script).read().splitlines() if a.script else \
            ['d ' + a.d] + [k for line in a.play for k in keys(line)]
        same, out, _ = one(script, True)
        if a.play is not None:
            print(show(out))
        print('same' if same else 'DIFFERENT')
        sys.exit(0 if same else 1)
    bad, n = 0, a.bot or a.state or 0
    for k in range(n):
        rng = random.Random(a.seed * 1000 + k)
        date = '%d %d %d' % (rng.randint(1, 12), rng.randint(1, 28), rng.randint(72, 135))
        script = ['d ' + date] + keys(rng.choice(['нет', 'нет', 'да', 'н', 'abc', '']))
        if a.state:
            script = ['d ' + date, 's ' + ' '.join(map(str, state(rng)))] + keys('нет') + keys('восстанови')
        bot = Bot(rng, rng.randint(a.lines // 4, a.lines))
        if a.state:
            bot.opening = rng.choice([[], [], ['взорви'], ['эффект', 'да'], ['счет', 'да'], ['взорви прут']])
        same, out, script = one(script, a.v, bot)
        txt = show(out)
        score = re.findall(r'ТЫ НАБРАЛ +(\d+)', txt)
        print('%3d: %s (%s; %d lines, %d places, %s)' % (
            k, 'same' if same else 'DIFFERENT', date, bot.n, len(bot.seen),
            'the score %s' % score[-1] if score else 'ended' if not out.endswith(b'>') else 'stopped'))
        if not same:
            bad += 1
            open('/tmp/advent-failed-%d.txt' % k, 'w').write('\n'.join(script) + '\n')
    print('%d of %d the same' % (n - bad, n))
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    main()
